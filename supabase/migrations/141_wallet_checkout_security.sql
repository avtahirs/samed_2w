begin;

create or replace function public.current_billing_context()
returns table(
  user_id uuid,
  company_id uuid,
  company_name text,
  can_company_view boolean,
  can_company_manage boolean,
  personal_balance_credits integer,
  company_balance_credits integer
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  v_user uuid:=auth.uid();
  v_company uuid;
  v_company_name text;
  v_personal integer:=0;
  v_company_balance integer:=0;
  v_view boolean:=false;
  v_manage boolean:=false;
begin
  if v_user is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  select cm.company_id,c.name
  into v_company,v_company_name
  from public.company_members cm
  join public.companies c on c.id=cm.company_id and c.is_active
  where cm.user_id=v_user
  order by cm.company_id
  limit 1;

  select coalesce(w.balance_credits,0)
  into v_personal
  from (select v_user as user_id) x
  left join public.personal_credit_wallets w on w.user_id=x.user_id;

  if v_company is not null then
    v_view:=public.company_user_has_permission(v_company,v_user,'billing.view');
    v_manage:=public.company_user_has_permission(v_company,v_user,'billing.manage');

    if v_view or v_manage then
      select coalesce(w.balance_credits,0)
      into v_company_balance
      from (select v_company as company_id) x
      left join public.company_credit_wallets w on w.company_id=x.company_id;
    end if;
  end if;

  return query select
    v_user,v_company,v_company_name,v_view,v_manage,
    coalesce(v_personal,0),coalesce(v_company_balance,0);
end $$;

create or replace function public.create_zero_credit_order(
  p_owner_kind text,
  p_company uuid,
  p_package_code text,
  p_payment_method text,
  p_operation_key text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_user uuid:=auth.uid();
  s public.payment_settings;
  pkg public.credit_packages;
  method_row public.payment_method_catalog;
  existing public.payment_orders;
  order_id uuid;
  new_balance integer;
begin
  if v_user is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_owner_kind not in ('person','company')
  then raise exception 'invalid billing owner'; end if;

  if char_length(trim(coalesce(p_operation_key,''))) not between 16 and 120
  then raise exception 'invalid operation key'; end if;

  perform pg_advisory_xact_lock(
    hashtextextended(v_user::text||':credit-order:'||trim(p_operation_key),0)
  );

  select * into existing
  from public.payment_orders
  where created_by=v_user
    and idempotency_key=trim(p_operation_key)
  for update;

  if existing.id is not null then
    if existing.owner_kind<>p_owner_kind
       or existing.package_code<>p_package_code
       or existing.payment_method<>p_payment_method
       or coalesce(existing.company_id,'00000000-0000-0000-0000-000000000000'::uuid)
          <>coalesce(p_company,'00000000-0000-0000-0000-000000000000'::uuid)
    then raise exception 'operation key reused with different payment data'; end if;

    return existing.id;
  end if;

  select * into s from public.payment_settings where id=1 for update;
  if s.checkout_mode<>'preview_zero' or not s.zero_amount_active
  then raise exception 'zero amount checkout is not active'; end if;

  select * into pkg
  from public.credit_packages
  where code=p_package_code and is_active
  for update;

  if pkg.code is null or pkg.price_try<>0
  then raise exception 'credit package unavailable'; end if;

  select * into method_row
  from public.payment_method_catalog
  where code=p_payment_method and zero_mode_enabled
  for update;

  if method_row.code is null
  then raise exception 'payment method unavailable'; end if;

  if p_owner_kind='company' then
    if p_company is null
       or not method_row.supports_company
       or not public.company_user_has_permission(p_company,v_user,'billing.manage')
    then raise exception 'company billing permission required'; end if;

    if exists(
      select 1 from public.payment_orders o
      where o.owner_kind='company'
        and o.company_id=p_company
        and o.status='completed_zero'
    ) then
      raise exception 'preview zero amount Credit grant already used for this company';
    end if;
  else
    if not method_row.supports_individual
    then raise exception 'payment method unavailable for personal wallet'; end if;

    if exists(
      select 1 from public.payment_orders o
      where o.owner_kind='person'
        and o.user_id=v_user
        and o.status='completed_zero'
    ) then
      raise exception 'preview zero amount Credit grant already used for this user';
    end if;
  end if;

  insert into public.payment_orders(
    owner_kind,user_id,company_id,created_by,package_code,credits,payment_method,
    currency,subtotal,tax_amount,total_amount,status,invoice_status,idempotency_key,
    completed_at,metadata
  ) values(
    p_owner_kind,
    case when p_owner_kind='person' then v_user else null end,
    case when p_owner_kind='company' then p_company else null end,
    v_user,pkg.code,pkg.credits,method_row.code,
    'TRY',0,0,0,'completed_zero','not_required_zero_amount',
    trim(p_operation_key),clock_timestamp(),
    jsonb_build_object(
      'checkout_mode','preview_zero',
      'selected_payment_method',method_row.code,
      'payment_provider_called',false
    )
  ) returning id into order_id;

  if p_owner_kind='company' then
    insert into public.company_credit_wallets(company_id,balance_credits)
    values(p_company,pkg.credits)
    on conflict(company_id) do update
    set balance_credits=public.company_credit_wallets.balance_credits+pkg.credits,
        updated_at=clock_timestamp()
    returning balance_credits into new_balance;

    insert into public.company_credit_ledger(
      company_id,actor_user_id,delta_credits,balance_after,reason_code,note
    ) values(
      p_company,v_user,pkg.credits,new_balance,'grant',
      '0 TL tanıtım dönemi Credit yüklemesi · ödeme emri '||order_id::text
    );
  else
    insert into public.personal_credit_wallets(user_id,balance_credits)
    values(v_user,pkg.credits)
    on conflict(user_id) do update
    set balance_credits=public.personal_credit_wallets.balance_credits+pkg.credits,
        updated_at=clock_timestamp()
    returning balance_credits into new_balance;

    insert into public.personal_credit_ledger(
      user_id,delta_credits,balance_after,reason_code,reference_type,reference_id,note
    ) values(
      v_user,pkg.credits,new_balance,'grant','payment_order',order_id::text,
      '0 TL tanıtım dönemi Credit yüklemesi'
    );
  end if;

  insert into public.billing_documents(
    payment_order_id,document_type,status
  ) values(
    order_id,'none','not_required_zero_amount'
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    v_user,'zero_credit_order_completed','payment_order',order_id,
    jsonb_build_object(
      'owner_kind',p_owner_kind,
      'company_id',p_company,
      'package_code',pkg.code,
      'credits',pkg.credits,
      'payment_method',method_row.code,
      'total_amount',0,
      'currency','TRY'
    )
  );

  return order_id;
end $$;

revoke execute on function public.save_billing_profile(text,uuid,text,text,text,text,text,text,text)
from public,anon,authenticated;
grant execute on function public.save_billing_profile(text,uuid,text,text,text,text,text,text,text)
to authenticated;

revoke execute on function public.create_zero_credit_order(text,uuid,text,text,text)
from public,anon,authenticated;
grant execute on function public.create_zero_credit_order(text,uuid,text,text,text)
to authenticated;

revoke execute on function public.current_billing_context()
from public,anon,authenticated;
grant execute on function public.current_billing_context()
to authenticated;

commit;
