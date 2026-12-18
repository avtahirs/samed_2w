-- Refine WEONDU tax engine by revenue type.
-- Platform subscription/digital access is separated from transaction-linked commission/brokerage revenue.

alter table public.billing_profiles
  alter column service_use_scope drop not null,
  alter column service_use_scope drop default,
  alter column service_export_declaration set default false;

alter table public.payment_orders
  add column if not exists revenue_type text,
  add column if not exists transaction_scope text;

alter table public.payment_orders drop constraint if exists payment_orders_revenue_type_check;
alter table public.payment_orders add constraint payment_orders_revenue_type_check
  check(revenue_type is null or revenue_type in (
    'platform_subscription','credit_purchase','digital_feature','advertising',
    'transaction_commission','brokerage','success_fee','manual_service','other'
  ));

alter table public.payment_orders drop constraint if exists payment_orders_transaction_scope_check;
alter table public.payment_orders add constraint payment_orders_transaction_scope_check
  check(transaction_scope is null or transaction_scope in ('not_applicable','turkiye','abroad','mixed','unknown'));

create or replace function public.save_billing_profile_tax_v2(
  p_owner_kind text,p_company uuid,p_legal_name text,p_tax_number text,p_tax_office text,
  p_address text,p_city text,p_country text,p_billing_email text,p_billing_country_scope text,
  p_customer_tax_status text,p_foreign_vat_number text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare v_id uuid; v_user uuid:=auth.uid(); v_tax_status text;
begin
  if v_user is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if p_owner_kind not in ('person','company') then raise exception 'invalid billing owner'; end if;
  v_tax_status:=case when p_owner_kind='company' then 'business' else p_customer_tax_status end;
  if p_billing_country_scope not in ('turkiye','abroad') or v_tax_status not in ('business','consumer')
  then raise exception 'invalid billing tax profile'; end if;
  if char_length(trim(coalesce(p_legal_name,''))) not between 2 and 240
     or char_length(trim(coalesce(p_billing_email,''))) not between 5 and 320
     or position('@' in trim(p_billing_email))<2
     or char_length(coalesce(p_tax_number,''))>30 or char_length(coalesce(p_tax_office,''))>120
     or char_length(coalesce(p_address,''))>1000 or char_length(coalesce(p_city,''))>120
     or char_length(trim(coalesce(p_country,''))) not between 2 and 120
     or char_length(coalesce(p_foreign_vat_number,''))>80
  then raise exception 'invalid billing profile'; end if;

  if p_owner_kind='company' then
    if p_company is null or not public.company_user_has_permission(p_company,v_user,'billing.manage')
    then raise exception 'billing.manage permission required'; end if;
    insert into public.billing_profiles(
      owner_kind,company_id,legal_name,tax_number,tax_office,address,city,country,billing_email,
      billing_country_scope,customer_tax_status,foreign_vat_number,service_use_scope,
      service_export_declaration,created_by,updated_by
    ) values(
      'company',p_company,trim(p_legal_name),nullif(trim(coalesce(p_tax_number,'')),''),
      nullif(trim(coalesce(p_tax_office,'')),''),nullif(trim(coalesce(p_address,'')),''),
      nullif(trim(coalesce(p_city,'')),''),trim(p_country),lower(trim(p_billing_email)),
      p_billing_country_scope,'business',nullif(trim(coalesce(p_foreign_vat_number,'')),''),
      null,false,v_user,v_user
    )
    on conflict(company_id) where owner_kind='company' do update set
      legal_name=excluded.legal_name,tax_number=excluded.tax_number,tax_office=excluded.tax_office,
      address=excluded.address,city=excluded.city,country=excluded.country,billing_email=excluded.billing_email,
      billing_country_scope=excluded.billing_country_scope,customer_tax_status='business',
      foreign_vat_number=excluded.foreign_vat_number,service_use_scope=null,
      service_export_declaration=false,updated_by=v_user,updated_at=clock_timestamp()
    returning id into v_id;
  else
    insert into public.billing_profiles(
      owner_kind,user_id,legal_name,tax_number,tax_office,address,city,country,billing_email,
      billing_country_scope,customer_tax_status,foreign_vat_number,service_use_scope,
      service_export_declaration,created_by,updated_by
    ) values(
      'person',v_user,trim(p_legal_name),nullif(trim(coalesce(p_tax_number,'')),''),
      nullif(trim(coalesce(p_tax_office,'')),''),nullif(trim(coalesce(p_address,'')),''),
      nullif(trim(coalesce(p_city,'')),''),trim(p_country),lower(trim(p_billing_email)),
      p_billing_country_scope,v_tax_status,nullif(trim(coalesce(p_foreign_vat_number,'')),''),
      null,false,v_user,v_user
    )
    on conflict(user_id) where owner_kind='person' do update set
      legal_name=excluded.legal_name,tax_number=excluded.tax_number,tax_office=excluded.tax_office,
      address=excluded.address,city=excluded.city,country=excluded.country,billing_email=excluded.billing_email,
      billing_country_scope=excluded.billing_country_scope,customer_tax_status=excluded.customer_tax_status,
      foreign_vat_number=excluded.foreign_vat_number,service_use_scope=null,
      service_export_declaration=false,updated_by=v_user,updated_at=clock_timestamp()
    returning id into v_id;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(v_user,'billing_tax_profile_saved_v2','billing_profile',v_id,jsonb_build_object(
    'owner_kind',p_owner_kind,'company_id',p_company,'billing_country_scope',p_billing_country_scope,
    'customer_tax_status',v_tax_status));
  return v_id;
end $$;

create or replace function public.billing_tax_quote(
  p_owner_kind text,p_company uuid,p_subtotal numeric,p_revenue_type text,p_transaction_scope text default 'not_applicable'
) returns table(
  tax_treatment text,revenue_type text,customer_tax_status text,billing_country_scope text,country text,
  transaction_scope text,turkiye_vat_rate numeric,turkiye_vat_amount numeric,total_after_turkiye_vat numeric,
  foreign_tax_review_required boolean,commercial_checkout_blocked boolean,invoice_note text,explanation text
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  v_user uuid:=auth.uid(); p public.billing_profiles; s public.billing_settings;
  v_rate numeric; v_tax numeric; v_transactional boolean;
begin
  if v_user is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if p_owner_kind not in ('person','company') or p_subtotal<0 then raise exception 'invalid tax quote request'; end if;
  if p_revenue_type not in ('platform_subscription','credit_purchase','digital_feature','advertising','transaction_commission','brokerage','success_fee','manual_service','other')
  then raise exception 'invalid revenue type'; end if;
  if p_transaction_scope not in ('not_applicable','turkiye','abroad','mixed','unknown')
  then raise exception 'invalid transaction scope'; end if;

  if p_owner_kind='company' then
    if p_company is null or not (public.company_user_has_permission(p_company,v_user,'billing.view') or public.company_user_has_permission(p_company,v_user,'billing.manage'))
    then raise exception 'company billing permission required'; end if;
    select * into p from public.billing_profiles bp where bp.owner_kind='company' and bp.company_id=p_company;
  else
    select * into p from public.billing_profiles bp where bp.owner_kind='person' and bp.user_id=v_user;
  end if;
  select * into s from public.billing_settings where id=1;
  v_transactional:=p_revenue_type in ('transaction_commission','brokerage','success_fee','manual_service');

  if p.id is null then
    return query select 'profile_required'::text,p_revenue_type,null::text,null::text,null::text,p_transaction_scope,
      null::numeric,null::numeric,p_subtotal,true,true,null::text,'Vergi hesabı için fatura profilini tamamlayın.'::text;
    return;
  end if;

  if p.billing_country_scope='turkiye' then
    v_rate:=coalesce(s.turkiye_vat_rate,20); v_tax:=round(p_subtotal*v_rate/100,2);
    return query select 'tr_standard'::text,p_revenue_type,p.customer_tax_status,p.billing_country_scope,p.country,p_transaction_scope,
      v_rate,v_tax,p_subtotal+v_tax,false,false,
      ('TÜRKİYE KDV''si %'||trim(to_char(v_rate,'FM999990D00'))||' uygulanır.')::text,
      'Müşterinin fatura ülkesi TÜRKİYE olduğu için genel oran KDV uygulanır.'::text;
    return;
  end if;

  if v_transactional then
    if p_transaction_scope in ('turkiye','mixed') then
      v_rate:=coalesce(s.turkiye_vat_rate,20); v_tax:=round(p_subtotal*v_rate/100,2);
      return query select 'tr_transaction_linked'::text,p_revenue_type,p.customer_tax_status,p.billing_country_scope,p.country,p_transaction_scope,
        v_rate,v_tax,p_subtotal+v_tax,false,false,
        ('İşleme bağlı hizmet bedeline TÜRKİYE KDV''si %'||trim(to_char(v_rate,'FM999990D00'))||' uygulanır.')::text,
        'Komisyon/aracılık/başarı primi TÜRKİYE''deki veya TÜRKİYE ile doğrudan bağlantılı işleme bağlıdır; hizmet ihracı otomatik uygulanmaz.'::text;
      return;
    elsif p_transaction_scope in ('unknown','not_applicable') then
      return query select 'transaction_review_required'::text,p_revenue_type,p.customer_tax_status,p.billing_country_scope,p.country,p_transaction_scope,
        null::numeric,null::numeric,p_subtotal,true,true,null::text,
        'İşleme bağlı gelirde işlem coğrafyası belirlenmeden KDV kararı verilemez.'::text;
      return;
    end if;
  end if;

  if p_revenue_type='advertising' and p_transaction_scope in ('turkiye','mixed','unknown') then
    return query select 'advertising_review_required'::text,p_revenue_type,p.customer_tax_status,p.billing_country_scope,p.country,p_transaction_scope,
      null::numeric,null::numeric,p_subtotal,true,true,null::text,
      'Yurt dışı reklam/sponsorlu görünürlük gelirinde hedef pazar ve hizmetten faydalanma yeri ayrıca değerlendirilmelidir.'::text;
    return;
  end if;

  if p.customer_tax_status='business' then
    return query select 'service_export_b2b'::text,p_revenue_type,p.customer_tax_status,p.billing_country_scope,p.country,p_transaction_scope,
      0::numeric,0::numeric,p_subtotal,false,false,
      '3065 sayılı KDV Kanunu 11/1-a ve 12/2 kapsamında hizmet ihracı nedeniyle KDV hesaplanmamıştır.'::text,
      case when v_transactional
        then 'Yurt dışı müşteriye verilen işleme bağlı hizmetin işlem coğrafyası yurt dışıdır; TÜRKİYE KDV''si hesaplanmaz.'
        else 'Yurt dışındaki işletmeye sağlanan genel WEONDU aboneliği/dijital platform erişimi hizmet ihracı olarak değerlendirilir. Müşterinin WEONDU üzerinden hangi ülkelerle ticaret yaptığı ayrıca sorulmaz.'
      end::text;
    return;
  end if;

  return query select 'foreign_b2c_review'::text,p_revenue_type,p.customer_tax_status,p.billing_country_scope,p.country,p_transaction_scope,
    0::numeric,0::numeric,p_subtotal,true,true,
    'TÜRKİYE KDV''si yönünden yurt dışı hizmet değerlendirmesi yapılmıştır; yabancı ülke VAT/GST yükümlülüğü ayrıca belirlenmelidir.'::text,
    'Yurt dışındaki bireysel müşteride ilgili ülkenin elektronik hizmet VAT/GST kuralları belirlenmeden ticari tahsilat açılmaz.'::text;
end $$;

create or replace function public.current_billing_tax_quote(
  p_owner_kind text,p_company uuid default null,p_subtotal numeric default 0
) returns table(
  tax_treatment text,customer_tax_status text,billing_country_scope text,service_use_scope text,country text,
  turkiye_vat_rate numeric,turkiye_vat_amount numeric,total_after_turkiye_vat numeric,
  foreign_tax_review_required boolean,commercial_checkout_blocked boolean,invoice_note text,explanation text
)
language sql stable security definer set search_path=public
as $$
  select q.tax_treatment,q.customer_tax_status,q.billing_country_scope,null::text,q.country,
    q.turkiye_vat_rate,q.turkiye_vat_amount,q.total_after_turkiye_vat,
    q.foreign_tax_review_required,q.commercial_checkout_blocked,q.invoice_note,q.explanation
  from public.billing_tax_quote(p_owner_kind,p_company,p_subtotal,'platform_subscription','not_applicable') q
$$;

revoke execute on function public.save_billing_profile_tax_v2(text,uuid,text,text,text,text,text,text,text,text,text,text)
from public,anon,authenticated;
grant execute on function public.save_billing_profile_tax_v2(text,uuid,text,text,text,text,text,text,text,text,text,text)
to authenticated;
revoke execute on function public.billing_tax_quote(text,uuid,numeric,text,text) from public,anon,authenticated;
grant execute on function public.billing_tax_quote(text,uuid,numeric,text,text) to authenticated;
