begin;

create table if not exists public.payment_settings(
  id smallint primary key default 1 check(id=1),
  checkout_mode text not null default 'preview_zero'
    check(checkout_mode in ('preview_zero','commercial')),
  currency text not null default 'TRY'
    check(currency ~ '^[A-Z]{3}$'),
  zero_amount_active boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);

insert into public.payment_settings(id,checkout_mode,currency,zero_amount_active)
values(1,'preview_zero','TRY',true)
on conflict(id) do nothing;

create table if not exists public.credit_packages(
  code text primary key,
  label text not null,
  credits integer not null check(credits between 1 and 10000000),
  price_try numeric(14,2) not null default 0 check(price_try>=0),
  is_active boolean not null default true,
  sort_order integer not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.credit_packages(code,label,credits,price_try,sort_order)
values
  ('starter_100','100 Credit',100,0,10),
  ('growth_500','500 Credit',500,0,20),
  ('scale_1000','1.000 Credit',1000,0,30)
on conflict(code) do update
set label=excluded.label,
    credits=excluded.credits,
    price_try=0,
    is_active=true,
    sort_order=excluded.sort_order,
    updated_at=clock_timestamp();

create table if not exists public.payment_method_catalog(
  code text primary key,
  label text not null,
  channel text not null,
  description text not null,
  supports_individual boolean not null default true,
  supports_company boolean not null default true,
  zero_mode_enabled boolean not null default true,
  commercial_enabled boolean not null default false,
  sort_order integer not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

insert into public.payment_method_catalog(
  code,label,channel,description,supports_individual,supports_company,zero_mode_enabled,commercial_enabled,sort_order
) values
  ('card','Kredi Kartı','card','Kredi kartı ile ödeme.',true,true,true,false,10),
  ('debit_card','Banka Kartı','card','Banka/debit kartı ile ödeme.',true,true,true,false,20),
  ('mobile_billing','Telefon Faturasına Yansıt','mobile','Mobil operatör faturası veya uygun ön ödemeli hat bakiyesi üzerinden ödeme.',true,false,true,false,30),
  ('fast_transfer','FAST','bank','FAST ile banka hesabından ödeme.',true,true,true,false,40),
  ('bank_transfer','Havale / EFT','bank','Banka hesabından havale veya EFT ile ödeme.',true,true,true,false,50),
  ('qr','QR ile Ödeme','qr','Desteklenen banka veya ödeme uygulaması ile QR ödeme.',true,true,true,false,60),
  ('digital_wallet','Dijital Cüzdan','wallet','Desteklenen dijital cüzdan ile ödeme.',true,true,true,false,70)
on conflict(code) do update
set label=excluded.label,
    channel=excluded.channel,
    description=excluded.description,
    supports_individual=excluded.supports_individual,
    supports_company=excluded.supports_company,
    zero_mode_enabled=true,
    updated_at=clock_timestamp();

create table if not exists public.billing_profiles(
  id uuid primary key default gen_random_uuid(),
  owner_kind text not null check(owner_kind in ('person','company')),
  user_id uuid references public.profiles(id) on delete cascade,
  company_id uuid references public.companies(id) on delete cascade,
  legal_name text not null,
  tax_number text,
  tax_office text,
  address text,
  city text,
  country text not null default 'TÜRKİYE',
  billing_email text not null,
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check(
    (owner_kind='person' and user_id is not null and company_id is null)
    or
    (owner_kind='company' and company_id is not null and user_id is null)
  )
);

create unique index if not exists billing_profiles_person_uidx
  on public.billing_profiles(user_id)
  where owner_kind='person';

create unique index if not exists billing_profiles_company_uidx
  on public.billing_profiles(company_id)
  where owner_kind='company';

create table if not exists public.payment_orders(
  id uuid primary key default gen_random_uuid(),
  owner_kind text not null check(owner_kind in ('person','company')),
  user_id uuid references public.profiles(id) on delete set null,
  company_id uuid references public.companies(id) on delete set null,
  created_by uuid not null references public.profiles(id),
  package_code text not null references public.credit_packages(code),
  credits integer not null check(credits>0),
  payment_method text not null references public.payment_method_catalog(code),
  currency text not null default 'TRY' check(currency ~ '^[A-Z]{3}$'),
  subtotal numeric(14,2) not null default 0 check(subtotal>=0),
  tax_amount numeric(14,2) not null default 0 check(tax_amount>=0),
  total_amount numeric(14,2) not null default 0 check(total_amount>=0),
  status text not null
    check(status in ('pending','paid','completed_zero','failed','cancelled','refunded')),
  provider_code text,
  provider_payment_id text,
  provider_reference text,
  invoice_status text not null default 'not_required_zero_amount'
    check(invoice_status in ('not_required_zero_amount','pending','issued','failed','cancelled')),
  idempotency_key text not null,
  metadata jsonb not null default '{}'::jsonb,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check(
    (owner_kind='person' and user_id is not null and company_id is null)
    or
    (owner_kind='company' and company_id is not null and user_id is null)
  ),
  unique(created_by,idempotency_key)
);

create index if not exists payment_orders_owner_person_idx
  on public.payment_orders(user_id,created_at desc)
  where owner_kind='person';

create index if not exists payment_orders_owner_company_idx
  on public.payment_orders(company_id,created_at desc)
  where owner_kind='company';

create table if not exists public.billing_documents(
  id uuid primary key default gen_random_uuid(),
  payment_order_id uuid not null unique references public.payment_orders(id) on delete cascade,
  document_type text not null default 'none'
    check(document_type in ('none','e_invoice','e_archive')),
  status text not null
    check(status in ('not_required_zero_amount','pending','issued','failed','cancelled')),
  external_document_id text,
  document_number text,
  storage_path text,
  issued_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.payment_settings enable row level security;
alter table public.credit_packages enable row level security;
alter table public.payment_method_catalog enable row level security;
alter table public.billing_profiles enable row level security;
alter table public.payment_orders enable row level security;
alter table public.billing_documents enable row level security;

drop policy if exists payment_settings_read on public.payment_settings;
create policy payment_settings_read on public.payment_settings
for select to authenticated using(true);

drop policy if exists credit_packages_read on public.credit_packages;
create policy credit_packages_read on public.credit_packages
for select to authenticated using(is_active);

drop policy if exists payment_method_catalog_read on public.payment_method_catalog;
create policy payment_method_catalog_read on public.payment_method_catalog
for select to authenticated using(zero_mode_enabled or commercial_enabled);

drop policy if exists billing_profiles_read on public.billing_profiles;
create policy billing_profiles_read on public.billing_profiles
for select to authenticated using(
  (owner_kind='person' and user_id=auth.uid())
  or
  (
    owner_kind='company'
    and public.company_user_has_permission(company_id,auth.uid(),'billing.view')
  )
  or public.platform_owner()
);

drop policy if exists payment_orders_read on public.payment_orders;
create policy payment_orders_read on public.payment_orders
for select to authenticated using(
  (owner_kind='person' and user_id=auth.uid())
  or
  (
    owner_kind='company'
    and public.company_user_has_permission(company_id,auth.uid(),'billing.view')
  )
  or public.platform_owner()
);

drop policy if exists billing_documents_read on public.billing_documents;
create policy billing_documents_read on public.billing_documents
for select to authenticated using(
  exists(
    select 1
    from public.payment_orders o
    where o.id=payment_order_id
      and (
        (o.owner_kind='person' and o.user_id=auth.uid())
        or
        (
          o.owner_kind='company'
          and public.company_user_has_permission(o.company_id,auth.uid(),'billing.view')
        )
        or public.platform_owner()
      )
  )
);

revoke insert,update,delete on
  public.payment_settings,
  public.credit_packages,
  public.payment_method_catalog,
  public.billing_profiles,
  public.payment_orders,
  public.billing_documents
from anon,authenticated;

grant select on
  public.payment_settings,
  public.credit_packages,
  public.payment_method_catalog,
  public.billing_profiles,
  public.payment_orders,
  public.billing_documents
to authenticated;

create or replace function public.save_billing_profile(
  p_owner_kind text,
  p_company uuid,
  p_legal_name text,
  p_tax_number text,
  p_tax_office text,
  p_address text,
  p_city text,
  p_country text,
  p_billing_email text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  v_id uuid;
  v_user uuid:=auth.uid();
begin
  if v_user is null or not public.is_active_user()
  then raise exception 'active account required'; end if;

  if p_owner_kind not in ('person','company')
  then raise exception 'invalid billing owner'; end if;

  if char_length(trim(coalesce(p_legal_name,''))) not between 2 and 240
     or char_length(trim(coalesce(p_billing_email,''))) not between 5 and 320
     or position('@' in trim(p_billing_email))<2
     or char_length(coalesce(p_tax_number,''))>30
     or char_length(coalesce(p_tax_office,''))>120
     or char_length(coalesce(p_address,''))>1000
     or char_length(coalesce(p_city,''))>120
     or char_length(coalesce(p_country,''))>120
  then raise exception 'invalid billing profile'; end if;

  if p_owner_kind='company' then
    if p_company is null
       or not public.company_user_has_permission(p_company,v_user,'billing.manage')
    then raise exception 'billing.manage permission required'; end if;

    insert into public.billing_profiles(
      owner_kind,company_id,legal_name,tax_number,tax_office,address,city,country,
      billing_email,created_by,updated_by
    ) values(
      'company',p_company,trim(p_legal_name),nullif(trim(coalesce(p_tax_number,'')),''),
      nullif(trim(coalesce(p_tax_office,'')),''),
      nullif(trim(coalesce(p_address,'')),''),
      nullif(trim(coalesce(p_city,'')),''),
      coalesce(nullif(trim(coalesce(p_country,'')),''),'TÜRKİYE'),
      lower(trim(p_billing_email)),v_user,v_user
    )
    on conflict(company_id) where owner_kind='company'
    do update set
      legal_name=excluded.legal_name,
      tax_number=excluded.tax_number,
      tax_office=excluded.tax_office,
      address=excluded.address,
      city=excluded.city,
      country=excluded.country,
      billing_email=excluded.billing_email,
      updated_by=v_user,
      updated_at=clock_timestamp()
    returning id into v_id;

  else
    insert into public.billing_profiles(
      owner_kind,user_id,legal_name,tax_number,tax_office,address,city,country,
      billing_email,created_by,updated_by
    ) values(
      'person',v_user,trim(p_legal_name),nullif(trim(coalesce(p_tax_number,'')),''),
      nullif(trim(coalesce(p_tax_office,'')),''),
      nullif(trim(coalesce(p_address,'')),''),
      nullif(trim(coalesce(p_city,'')),''),
      coalesce(nullif(trim(coalesce(p_country,'')),''),'TÜRKİYE'),
      lower(trim(p_billing_email)),v_user,v_user
    )
    on conflict(user_id) where owner_kind='person'
    do update set
      legal_name=excluded.legal_name,
      tax_number=excluded.tax_number,
      tax_office=excluded.tax_office,
      address=excluded.address,
      city=excluded.city,
      country=excluded.country,
      billing_email=excluded.billing_email,
      updated_by=v_user,
      updated_at=clock_timestamp()
    returning id into v_id;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(v_user,'billing_profile_saved','billing_profile',v_id,
    jsonb_build_object('owner_kind',p_owner_kind,'company_id',p_company));

  return v_id;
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
  else
    if not method_row.supports_individual
    then raise exception 'payment method unavailable for personal wallet'; end if;
  end if;

  if p_owner_kind='company' then
    if exists(
      select 1 from public.payment_orders o
      where o.owner_kind='company'
        and o.company_id=p_company
        and o.status='completed_zero'
    ) then
      raise exception 'preview zero amount Credit grant already used for this company';
    end if;
  else
    if exists(
      select 1 from public.payment_orders o
      where o.owner_kind='person'
        and o.user_id=v_user
        and o.status='completed_zero'
    ) then
      raise exception 'preview zero amount Credit grant already used for this user';
    end if;
  end if;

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


commit;
