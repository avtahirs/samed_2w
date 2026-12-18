-- WEONDU billing tax engine
-- TÜRKİYE standard VAT, service-export treatment, and foreign B2C review gate.

alter table public.billing_settings
  add column if not exists turkiye_vat_rate numeric(5,2) not null default 20
    check(turkiye_vat_rate>=0 and turkiye_vat_rate<=100);

alter table public.billing_profiles
  add column if not exists billing_country_scope text,
  add column if not exists customer_tax_status text,
  add column if not exists service_use_scope text,
  add column if not exists foreign_vat_number text,
  add column if not exists service_export_declaration boolean;

update public.billing_profiles
set billing_country_scope=case
      when lower(trim(coalesce(country,''))) in ('türkiye','turkiye','turkey','tr') then 'turkiye'
      else 'abroad'
    end
where billing_country_scope is null;

update public.billing_profiles
set customer_tax_status=case when owner_kind='company' then 'business' else 'consumer' end
where customer_tax_status is null;

update public.billing_profiles set service_use_scope='turkiye' where service_use_scope is null;
update public.billing_profiles set service_export_declaration=false where service_export_declaration is null;

alter table public.billing_profiles
  alter column billing_country_scope set default 'turkiye',
  alter column billing_country_scope set not null,
  alter column customer_tax_status set default 'consumer',
  alter column customer_tax_status set not null,
  alter column service_use_scope set default 'turkiye',
  alter column service_use_scope set not null,
  alter column service_export_declaration set default false,
  alter column service_export_declaration set not null;

alter table public.billing_profiles drop constraint if exists billing_profiles_country_scope_check;
alter table public.billing_profiles add constraint billing_profiles_country_scope_check
  check(billing_country_scope in ('turkiye','abroad'));
alter table public.billing_profiles drop constraint if exists billing_profiles_tax_status_check;
alter table public.billing_profiles add constraint billing_profiles_tax_status_check
  check(customer_tax_status in ('business','consumer'));
alter table public.billing_profiles drop constraint if exists billing_profiles_service_use_scope_check;
alter table public.billing_profiles add constraint billing_profiles_service_use_scope_check
  check(service_use_scope in ('turkiye','abroad'));
alter table public.billing_profiles drop constraint if exists billing_profiles_foreign_vat_number_length_check;
alter table public.billing_profiles add constraint billing_profiles_foreign_vat_number_length_check
  check(foreign_vat_number is null or char_length(foreign_vat_number)<=80);

alter table public.payment_orders
  add column if not exists tax_treatment text,
  add column if not exists tax_rate numeric(5,2),
  add column if not exists tax_jurisdiction text,
  add column if not exists tax_note text,
  add column if not exists foreign_tax_review_required boolean not null default false;

alter table public.payment_orders drop constraint if exists payment_orders_tax_rate_check;
alter table public.payment_orders add constraint payment_orders_tax_rate_check
  check(tax_rate is null or (tax_rate>=0 and tax_rate<=100));

update public.payment_orders
set tax_treatment=coalesce(tax_treatment,'zero_amount'),
    tax_rate=coalesce(tax_rate,0),
    tax_jurisdiction=coalesce(tax_jurisdiction,'NONE'),
    tax_note=coalesce(tax_note,'0 tutarlı tanıtım işlemi; vergi hesaplanmadı.'),
    foreign_tax_review_required=false
where status='completed_zero';

create or replace function public.save_billing_profile_tax(
  p_owner_kind text,p_company uuid,p_legal_name text,p_tax_number text,p_tax_office text,
  p_address text,p_city text,p_country text,p_billing_email text,p_billing_country_scope text,
  p_customer_tax_status text,p_service_use_scope text,p_foreign_vat_number text,
  p_service_export_declaration boolean
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_id uuid;
  v_user uuid:=auth.uid();
  v_tax_status text;
begin
  if v_user is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if p_owner_kind not in ('person','company') then raise exception 'invalid billing owner'; end if;
  v_tax_status:=case when p_owner_kind='company' then 'business' else p_customer_tax_status end;
  if p_billing_country_scope not in ('turkiye','abroad')
     or v_tax_status not in ('business','consumer')
     or p_service_use_scope not in ('turkiye','abroad')
  then raise exception 'invalid billing tax profile'; end if;
  if char_length(trim(coalesce(p_legal_name,''))) not between 2 and 240
     or char_length(trim(coalesce(p_billing_email,''))) not between 5 and 320
     or position('@' in trim(p_billing_email))<2
     or char_length(coalesce(p_tax_number,''))>30
     or char_length(coalesce(p_tax_office,''))>120
     or char_length(coalesce(p_address,''))>1000
     or char_length(coalesce(p_city,''))>120
     or char_length(trim(coalesce(p_country,''))) not between 2 and 120
     or char_length(coalesce(p_foreign_vat_number,''))>80
  then raise exception 'invalid billing profile'; end if;

  if p_owner_kind='company' then
    if p_company is null or not public.company_user_has_permission(p_company,v_user,'billing.manage')
    then raise exception 'billing.manage permission required'; end if;
    insert into public.billing_profiles(
      owner_kind,company_id,legal_name,tax_number,tax_office,address,city,country,billing_email,
      billing_country_scope,customer_tax_status,service_use_scope,foreign_vat_number,
      service_export_declaration,created_by,updated_by
    ) values(
      'company',p_company,trim(p_legal_name),nullif(trim(coalesce(p_tax_number,'')),''),
      nullif(trim(coalesce(p_tax_office,'')),''),nullif(trim(coalesce(p_address,'')),''),
      nullif(trim(coalesce(p_city,'')),''),trim(p_country),lower(trim(p_billing_email)),
      p_billing_country_scope,'business',p_service_use_scope,
      nullif(trim(coalesce(p_foreign_vat_number,'')),''),coalesce(p_service_export_declaration,false),
      v_user,v_user
    )
    on conflict(company_id) where owner_kind='company'
    do update set legal_name=excluded.legal_name,tax_number=excluded.tax_number,
      tax_office=excluded.tax_office,address=excluded.address,city=excluded.city,country=excluded.country,
      billing_email=excluded.billing_email,billing_country_scope=excluded.billing_country_scope,
      customer_tax_status='business',service_use_scope=excluded.service_use_scope,
      foreign_vat_number=excluded.foreign_vat_number,
      service_export_declaration=excluded.service_export_declaration,
      updated_by=v_user,updated_at=clock_timestamp()
    returning id into v_id;
  else
    insert into public.billing_profiles(
      owner_kind,user_id,legal_name,tax_number,tax_office,address,city,country,billing_email,
      billing_country_scope,customer_tax_status,service_use_scope,foreign_vat_number,
      service_export_declaration,created_by,updated_by
    ) values(
      'person',v_user,trim(p_legal_name),nullif(trim(coalesce(p_tax_number,'')),''),
      nullif(trim(coalesce(p_tax_office,'')),''),nullif(trim(coalesce(p_address,'')),''),
      nullif(trim(coalesce(p_city,'')),''),trim(p_country),lower(trim(p_billing_email)),
      p_billing_country_scope,v_tax_status,p_service_use_scope,
      nullif(trim(coalesce(p_foreign_vat_number,'')),''),coalesce(p_service_export_declaration,false),
      v_user,v_user
    )
    on conflict(user_id) where owner_kind='person'
    do update set legal_name=excluded.legal_name,tax_number=excluded.tax_number,
      tax_office=excluded.tax_office,address=excluded.address,city=excluded.city,country=excluded.country,
      billing_email=excluded.billing_email,billing_country_scope=excluded.billing_country_scope,
      customer_tax_status=excluded.customer_tax_status,service_use_scope=excluded.service_use_scope,
      foreign_vat_number=excluded.foreign_vat_number,
      service_export_declaration=excluded.service_export_declaration,
      updated_by=v_user,updated_at=clock_timestamp()
    returning id into v_id;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(v_user,'billing_tax_profile_saved','billing_profile',v_id,jsonb_build_object(
    'owner_kind',p_owner_kind,'company_id',p_company,'billing_country_scope',p_billing_country_scope,
    'customer_tax_status',v_tax_status,'service_use_scope',p_service_use_scope,
    'service_export_declaration',coalesce(p_service_export_declaration,false)));
  return v_id;
end $$;

create or replace function public.current_billing_tax_quote(
  p_owner_kind text,p_company uuid default null,p_subtotal numeric default 0
) returns table(
  tax_treatment text,customer_tax_status text,billing_country_scope text,service_use_scope text,
  country text,turkiye_vat_rate numeric,turkiye_vat_amount numeric,total_after_turkiye_vat numeric,
  foreign_tax_review_required boolean,commercial_checkout_blocked boolean,invoice_note text,explanation text
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  v_user uuid:=auth.uid();
  p public.billing_profiles;
  s public.billing_settings;
  v_rate numeric;
  v_tax numeric;
begin
  if v_user is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if p_owner_kind not in ('person','company') or p_subtotal<0 then raise exception 'invalid tax quote request'; end if;

  if p_owner_kind='company' then
    if p_company is null or not (
      public.company_user_has_permission(p_company,v_user,'billing.view')
      or public.company_user_has_permission(p_company,v_user,'billing.manage')
    ) then raise exception 'company billing permission required'; end if;
    select * into p from public.billing_profiles bp
      where bp.owner_kind='company' and bp.company_id=p_company;
  else
    select * into p from public.billing_profiles bp
      where bp.owner_kind='person' and bp.user_id=v_user;
  end if;
  select * into s from public.billing_settings where id=1;

  if p.id is null then
    return query select 'profile_required'::text,null::text,null::text,null::text,null::text,
      null::numeric,null::numeric,p_subtotal,true,true,null::text,
      'Vergi hesabı için fatura profilini tamamlayın.'::text;
    return;
  end if;

  if p.billing_country_scope='turkiye' or p.service_use_scope='turkiye' then
    v_rate:=coalesce(s.turkiye_vat_rate,20);
    v_tax:=round(p_subtotal*v_rate/100,2);
    return query select 'tr_standard'::text,p.customer_tax_status,p.billing_country_scope,
      p.service_use_scope,p.country,v_rate,v_tax,p_subtotal+v_tax,false,false,
      ('TÜRKİYE KDV''si %'||trim(to_char(v_rate,'FM999990D00'))||' uygulanır.')::text,
      case when p.billing_country_scope='abroad' and p.service_use_scope='turkiye'
        then 'Müşteri yurt dışında olsa da hizmetten TÜRKİYE''de yararlanıldığı beyan edildiği için TÜRKİYE KDV''si hesaplanır.'
        else 'TÜRKİYE içi vergilendirme.' end::text;
    return;
  end if;

  if not p.service_export_declaration then
    return query select 'export_evidence_required'::text,p.customer_tax_status,p.billing_country_scope,
      p.service_use_scope,p.country,null::numeric,null::numeric,p_subtotal,true,true,null::text,
      'Yurt dışı hizmet ihracı istisnası için yurt dışı müşteri ve hizmetten yurt dışında yararlanma beyanı tamamlanmalıdır.'::text;
    return;
  end if;

  if p.customer_tax_status='business' then
    return query select 'service_export_b2b'::text,p.customer_tax_status,p.billing_country_scope,
      p.service_use_scope,p.country,0::numeric,0::numeric,p_subtotal,false,false,
      '3065 sayılı KDV Kanunu 11/1-a ve 12/2 kapsamında hizmet ihracı nedeniyle KDV hesaplanmamıştır.'::text,
      'TÜRKİYE KDV''si hesaplanmaz. Müşterinin ülkesindeki reverse charge/VAT/GST yükümlülüğü ayrıca o ülke kurallarına göre değerlendirilir.'::text;
    return;
  end if;

  return query select 'service_export_b2c_foreign_review'::text,p.customer_tax_status,
    p.billing_country_scope,p.service_use_scope,p.country,0::numeric,0::numeric,p_subtotal,
    true,true,
    '3065 sayılı KDV Kanunu 11/1-a ve 12/2 kapsamında hizmet ihracı nedeniyle TÜRKİYE KDV''si hesaplanmamıştır.'::text,
    'TÜRKİYE KDV''si hesaplanmaz; ancak yabancı ülkedeki B2C VAT/GST yükümlülüğü ülke bazında belirlenmeden ticari tahsilat açılmaz.'::text;
end $$;

create or replace function public.public_tax_settings_snapshot()
returns table(turkiye_vat_rate numeric)
language sql stable security definer set search_path=public
as $$ select b.turkiye_vat_rate from public.billing_settings b where b.id=1 $$;

create or replace function public.admin_update_tax_settings(p_turkiye_vat_rate numeric)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.platform_owner() then raise exception 'platform owner required'; end if;
  if p_turkiye_vat_rate<0 or p_turkiye_vat_rate>100 then raise exception 'invalid VAT rate'; end if;
  update public.billing_settings set turkiye_vat_rate=p_turkiye_vat_rate,
    updated_at=clock_timestamp(),updated_by=auth.uid() where id=1;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'tax_settings_updated','billing_settings',null,
    jsonb_build_object('turkiye_vat_rate',p_turkiye_vat_rate));
end $$;

revoke execute on function public.save_billing_profile_tax(
  text,uuid,text,text,text,text,text,text,text,text,text,text,text,boolean
) from public,anon,authenticated;
grant execute on function public.save_billing_profile_tax(
  text,uuid,text,text,text,text,text,text,text,text,text,text,text,boolean
) to authenticated;
revoke execute on function public.current_billing_tax_quote(text,uuid,numeric) from public,anon,authenticated;
grant execute on function public.current_billing_tax_quote(text,uuid,numeric) to authenticated;
revoke execute on function public.public_tax_settings_snapshot() from public;
grant execute on function public.public_tax_settings_snapshot() to anon,authenticated;
revoke execute on function public.admin_update_tax_settings(numeric) from public,anon,authenticated;
grant execute on function public.admin_update_tax_settings(numeric) to authenticated;
