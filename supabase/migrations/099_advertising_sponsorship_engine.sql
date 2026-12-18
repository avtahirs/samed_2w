begin;

-- WEONDU Advertising & Sponsorship Engine
-- Three user-facing products only: Boost, Targeted Promotion and Sponsorship.
-- Advertising buys visibility, never trust, verification, capability or transaction ranking.

alter table public.company_credit_ledger drop constraint if exists company_credit_ledger_reason_code_check;
alter table public.company_credit_ledger add constraint company_credit_ledger_reason_code_check
  check(reason_code in ('usage','grant','purchase','adjustment','refund','advertising','advertising_refund'));

alter table public.platform_revenue_events
  add column if not exists user_id uuid references public.profiles(id) on delete set null;
create index if not exists platform_revenue_events_user_idx
  on public.platform_revenue_events(user_id,occurred_at desc);

create table if not exists public.advertising_settings(
  id smallint primary key default 1 check(id=1),
  mode text not null default 'commercial' check(mode in ('preview','commercial')),
  sponsored_share_percent integer not null default 15 check(sponsored_share_percent between 1 and 30),
  frequency_cap_daily integer not null default 3 check(frequency_cap_daily between 1 and 20),
  review_budget_threshold_credits integer not null default 1000 check(review_budget_threshold_credits between 1 and 10000000),
  quality_floor integer not null default 55 check(quality_floor between 0 and 100),
  attribution_days integer not null default 30 check(attribution_days between 1 and 90),
  max_active_campaigns_per_owner integer not null default 20 check(max_active_campaigns_per_owner between 1 and 100),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);

insert into public.advertising_settings(id) values(1)
on conflict(id) do nothing;

create table if not exists public.advertising_products(
  code text primary key,
  name text not null,
  billing_model text not null check(billing_model in ('fixed_daily','qualified_click','fixed_package')),
  base_credits integer not null check(base_credits between 1 and 1000000),
  min_budget_credits integer not null check(min_budget_credits between 1 and 10000000),
  max_budget_credits integer not null check(max_budget_credits between 1 and 10000000),
  min_days integer not null check(min_days between 1 and 365),
  max_days integer not null check(max_days between 1 and 365),
  requires_review boolean not null default false,
  description text not null,
  is_active boolean not null default true,
  sort_order integer not null default 0,
  updated_at timestamptz not null default now(),
  constraint advertising_product_budget_range check(max_budget_credits>=min_budget_credits),
  constraint advertising_product_day_range check(max_days>=min_days)
);

insert into public.advertising_products(
  code,name,billing_model,base_credits,min_budget_credits,max_budget_credits,min_days,max_days,
  requires_review,description,sort_order
) values
  ('boost','Öne Çıkar','fixed_daily',10,10,3000,1,30,false,
   'Talep, sunum, gönderi, şirket/profesyonel profil veya iş ilanına süre bazlı ek görünürlük.',10),
  ('targeted','Hedefli Tanıtım','qualified_click',2,50,10000,1,30,false,
   'Sektör, ülke, şehir, kategori ve anahtar kelime hedefleriyle nitelikli etkileşim kampanyası.',20),
  ('sponsorship','Sponsorluk','fixed_package',500,500,100000,7,90,true,
   'Kategori, sektör veya özel WEONDU alanlarında yönetim onaylı kurumsal sponsorluk.',30)
on conflict(code) do update set
  name=excluded.name,billing_model=excluded.billing_model,base_credits=excluded.base_credits,
  min_budget_credits=excluded.min_budget_credits,max_budget_credits=excluded.max_budget_credits,
  min_days=excluded.min_days,max_days=excluded.max_days,requires_review=excluded.requires_review,
  description=excluded.description,sort_order=excluded.sort_order,updated_at=clock_timestamp();

create table if not exists public.personal_credit_wallets(
  user_id uuid primary key references public.profiles(id) on delete cascade,
  balance_credits integer not null default 0 check(balance_credits>=0),
  updated_at timestamptz not null default now()
);

create table if not exists public.personal_credit_ledger(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  delta_credits integer not null check(delta_credits<>0),
  balance_after integer not null check(balance_after>=0),
  reason_code text not null check(reason_code in ('purchase','grant','adjustment','advertising','advertising_refund')),
  reference_type text,
  reference_id text,
  note text,
  created_at timestamptz not null default now()
);
create index if not exists personal_credit_ledger_user_idx
  on public.personal_credit_ledger(user_id,created_at desc);

create table if not exists public.ad_campaigns(
  id uuid primary key default gen_random_uuid(),
  product_code text not null references public.advertising_products(code),
  owner_kind text not null check(owner_kind in ('company','person')),
  owner_company_id uuid references public.companies(id) on delete cascade,
  owner_user_id uuid references public.profiles(id) on delete cascade,
  created_by uuid not null references public.profiles(id) on delete cascade,
  subject_type text not null check(subject_type in ('market_post','content_post','job_posting','company','professional_profile')),
  subject_id uuid not null,
  name text not null,
  objective text not null check(objective in ('visibility','qualified_visit','connect','offer','application','transaction')),
  placements text[] not null default array['discover']::text[],
  target_countries text[] not null default '{}',
  target_cities text[] not null default '{}',
  target_sectors text[] not null default '{}',
  target_categories text[] not null default '{}',
  target_keywords text[] not null default '{}',
  budget_credits integer not null check(budget_credits between 1 and 10000000),
  unit_price_credits integer not null check(unit_price_credits between 1 and 1000000),
  charged_credits integer not null default 0 check(charged_credits>=0),
  spent_credits integer not null default 0 check(spent_credits>=0),
  nominal_spent_credits integer not null default 0 check(nominal_spent_credits>=0),
  refunded_credits integer not null default 0 check(refunded_credits>=0),
  quality_score integer not null default 70 check(quality_score between 0 and 100),
  status text not null default 'draft' check(status in ('draft','pending_review','active','paused','completed','rejected','cancelled')),
  review_status text not null default 'not_required' check(review_status in ('not_required','pending','approved','rejected')),
  review_note text,
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  starts_at timestamptz not null default now(),
  ends_at timestamptz not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint ad_campaign_owner_exactly_one check(
    (owner_kind='company' and owner_company_id is not null and owner_user_id is null)
    or (owner_kind='person' and owner_user_id is not null and owner_company_id is null)
  ),
  constraint ad_campaign_name_len check(char_length(name) between 3 and 160),
  constraint ad_campaign_dates check(ends_at>starts_at),
  constraint ad_campaign_placements_nonempty check(cardinality(placements)>=1),
  constraint ad_campaign_placements_allowed check(placements <@ array['discover','feed','search','work']::text[]),
  constraint ad_campaign_spend_bounds check(
    spent_credits<=charged_credits and refunded_credits<=charged_credits
    and spent_credits+refunded_credits<=charged_credits and nominal_spent_credits<=budget_credits
  )
);

create index if not exists ad_campaigns_owner_company_idx on public.ad_campaigns(owner_company_id,created_at desc);
create index if not exists ad_campaigns_owner_user_idx on public.ad_campaigns(owner_user_id,created_at desc);
create index if not exists ad_campaigns_delivery_idx on public.ad_campaigns(status,starts_at,ends_at);
create index if not exists ad_campaigns_subject_idx on public.ad_campaigns(subject_type,subject_id);

create table if not exists public.ad_events(
  id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.ad_campaigns(id) on delete cascade,
  viewer_user_id uuid references public.profiles(id) on delete set null,
  event_type text not null check(event_type in ('impression','qualified_click','profile_view','save','connect','offer','accept','application','transaction')),
  surface text not null check(surface in ('discover','feed','search','work','direct','transaction')),
  charged_credits integer not null default 0 check(charged_credits>=0),
  viewer_city text,
  viewer_country text,
  viewer_sector text,
  dedupe_key text not null unique,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists ad_events_campaign_created_idx on public.ad_events(campaign_id,created_at desc);
create index if not exists ad_events_type_created_idx on public.ad_events(event_type,created_at desc);
create index if not exists ad_events_geo_idx on public.ad_events(viewer_country,viewer_city,created_at desc);

alter table public.advertising_settings enable row level security;
alter table public.advertising_products enable row level security;
alter table public.personal_credit_wallets enable row level security;
alter table public.personal_credit_ledger enable row level security;
alter table public.ad_campaigns enable row level security;
alter table public.ad_events enable row level security;

revoke all on public.advertising_settings,public.advertising_products,public.personal_credit_wallets,
  public.personal_credit_ledger,public.ad_campaigns,public.ad_events from anon,authenticated;

grant select on public.advertising_products to anon,authenticated;
grant select on public.advertising_settings,public.personal_credit_wallets,public.personal_credit_ledger,
  public.ad_campaigns,public.ad_events to authenticated;

drop policy if exists advertising_products_public_read on public.advertising_products;
create policy advertising_products_public_read on public.advertising_products for select using(is_active);

drop policy if exists advertising_settings_authenticated_read on public.advertising_settings;
create policy advertising_settings_authenticated_read on public.advertising_settings
for select to authenticated using(true);

drop policy if exists personal_credit_wallet_self_read on public.personal_credit_wallets;
create policy personal_credit_wallet_self_read on public.personal_credit_wallets
for select to authenticated using(
  user_id=auth.uid() or public.platform_has_any_permission(array['advertising.view','billing.view'])
);

drop policy if exists personal_credit_ledger_self_read on public.personal_credit_ledger;
create policy personal_credit_ledger_self_read on public.personal_credit_ledger
for select to authenticated using(
  user_id=auth.uid() or public.platform_has_any_permission(array['advertising.view','billing.view'])
);

drop policy if exists ad_campaigns_owner_read on public.ad_campaigns;
create policy ad_campaigns_owner_read on public.ad_campaigns
for select to authenticated using(
  created_by=auth.uid() or owner_user_id=auth.uid()
  or (owner_company_id is not null and public.is_company_member(owner_company_id))
  or public.platform_has_permission('advertising.view')
);

drop policy if exists ad_events_admin_read on public.ad_events;
create policy ad_events_admin_read on public.ad_events
for select to authenticated using(public.platform_has_permission('advertising.view'));

create or replace function public.ad_subject_owned(
  p_owner_kind text,p_company uuid,p_user uuid,p_subject_type text,p_subject uuid
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select case
    when p_subject_type='market_post' and p_owner_kind='company' then exists(
      select 1 from public.market_posts x where x.id=p_subject and x.company_id=p_company and x.status='active'
    )
    when p_subject_type='content_post' and p_owner_kind='company' then exists(
      select 1 from public.content_posts x where x.id=p_subject and x.company_id=p_company and x.status='published'
    )
    when p_subject_type='content_post' and p_owner_kind='person' then exists(
      select 1 from public.content_posts x where x.id=p_subject and x.author_user_id=p_user and x.status='published'
    )
    when p_subject_type='job_posting' and p_owner_kind='company' then exists(
      select 1 from public.job_postings x where x.id=p_subject and x.company_id=p_company and x.status='published'
    )
    when p_subject_type='company' and p_owner_kind='company' then exists(
      select 1 from public.companies x where x.id=p_subject and x.id=p_company and x.is_active
    )
    when p_subject_type='professional_profile' and p_owner_kind='person' then exists(
      select 1 from public.professional_profiles x where x.user_id=p_subject and x.user_id=p_user
    )
    else false
  end
$$;

create or replace function public.ad_campaign_owner_allowed(p_campaign uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1 from public.ad_campaigns c where c.id=p_campaign and (
      c.created_by=auth.uid() or c.owner_user_id=auth.uid()
      or (c.owner_company_id is not null and public.is_company_member(c.owner_company_id))
      or public.platform_has_permission('advertising.manage')
    )
  )
$$;

create or replace function public.ad_fund_campaign(p_campaign uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c public.ad_campaigns;
  s public.advertising_settings;
  new_balance integer;
begin
  select * into c from public.ad_campaigns where id=p_campaign for update;
  if c.id is null then raise exception 'campaign not found'; end if;
  if c.status not in ('draft','pending_review') then raise exception 'campaign cannot be funded'; end if;
  if c.review_status='pending' then raise exception 'campaign review required'; end if;
  if c.review_status='rejected' then raise exception 'campaign rejected'; end if;
  select * into s from public.advertising_settings where id=1;

  if s.mode='commercial' then
    if c.owner_kind='company' then
      insert into public.company_credit_wallets(company_id,balance_credits)
      values(c.owner_company_id,0) on conflict(company_id) do nothing;
      update public.company_credit_wallets
      set balance_credits=balance_credits-c.budget_credits,updated_at=clock_timestamp()
      where company_id=c.owner_company_id and balance_credits>=c.budget_credits
      returning balance_credits into new_balance;
      if not found then raise exception 'insufficient WEONDU Credit'; end if;
      insert into public.company_credit_ledger(
        company_id,actor_user_id,delta_credits,balance_after,reason_code,note
      ) values(
        c.owner_company_id,c.created_by,-c.budget_credits,new_balance,'advertising',
        'Reklam kampanya rezervi · '||c.name||' · '||c.id::text
      );
    else
      insert into public.personal_credit_wallets(user_id,balance_credits)
      values(c.owner_user_id,0) on conflict(user_id) do nothing;
      update public.personal_credit_wallets
      set balance_credits=balance_credits-c.budget_credits,updated_at=clock_timestamp()
      where user_id=c.owner_user_id and balance_credits>=c.budget_credits
      returning balance_credits into new_balance;
      if not found then raise exception 'insufficient WEONDU Credit'; end if;
      insert into public.personal_credit_ledger(
        user_id,delta_credits,balance_after,reason_code,reference_type,reference_id,note
      ) values(
        c.owner_user_id,-c.budget_credits,new_balance,'advertising','ad_campaign',c.id::text,
        'Reklam kampanya rezervi · '||c.name
      );
    end if;
  end if;

  update public.ad_campaigns
  set charged_credits=case when s.mode='commercial' then budget_credits else 0 end,
      status='active',updated_at=clock_timestamp()
  where id=c.id;
end $$;

revoke execute on function public.ad_fund_campaign(uuid) from public,anon,authenticated;

create or replace function public.create_ad_campaign(
  p_product_code text,p_owner_kind text,p_subject_type text,p_subject_id uuid,p_name text,p_objective text,
  p_placements text[],p_days integer,p_budget_credits integer,
  p_target_countries text[] default '{}',p_target_cities text[] default '{}',
  p_target_sectors text[] default '{}',p_target_categories text[] default '{}',
  p_target_keywords text[] default '{}'
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  p public.advertising_products;
  s public.advertising_settings;
  c uuid;
  v uuid;
  budget_value integer;
  needs_review boolean;
  active_count integer;
begin
  if auth.uid() is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if public.platform_owner() then raise exception 'platform owner account cannot buy advertising; use a Business or Work account'; end if;
  if p_owner_kind not in ('company','person') then raise exception 'invalid campaign owner'; end if;
  if p_subject_type not in ('market_post','content_post','job_posting','company','professional_profile') then raise exception 'invalid campaign subject'; end if;
  if p_objective not in ('visibility','qualified_visit','connect','offer','application','transaction') then raise exception 'invalid campaign objective'; end if;
  if p_name is null or char_length(trim(p_name)) not between 3 and 160 then raise exception 'invalid campaign name'; end if;
  if p_placements is null or cardinality(p_placements)<1
     or not (p_placements <@ array['discover','feed','search','work']::text[])
  then raise exception 'invalid placements'; end if;

  select * into p from public.advertising_products where code=p_product_code and is_active for share;
  if p.code is null then raise exception 'advertising product unavailable'; end if;
  select * into s from public.advertising_settings where id=1;
  if p_days not between p.min_days and p.max_days then raise exception 'invalid campaign duration'; end if;

  if p_owner_kind='company' then
    c:=public.current_company_id();
    if c is null then raise exception 'company required'; end if;
    if not public.current_company_has_permission('billing.manage') then raise exception 'billing.manage permission required'; end if;
  end if;

  if not public.ad_subject_owned(p_owner_kind,c,auth.uid(),p_subject_type,p_subject_id)
  then raise exception 'campaign subject not owned or unavailable'; end if;

  select count(*)::integer into active_count
  from public.ad_campaigns x
  where ((p_owner_kind='company' and x.owner_company_id=c) or (p_owner_kind='person' and x.owner_user_id=auth.uid()))
    and x.status in ('active','paused','pending_review');
  if active_count>=s.max_active_campaigns_per_owner then raise exception 'active campaign limit reached'; end if;

  if p.billing_model='fixed_daily' then budget_value:=p.base_credits*p_days;
  elsif p.billing_model='qualified_click' then budget_value:=coalesce(p_budget_credits,0);
  else budget_value:=coalesce(p_budget_credits,p.min_budget_credits);
  end if;
  if budget_value not between p.min_budget_credits and p.max_budget_credits then raise exception 'invalid campaign budget'; end if;

  needs_review:=p.requires_review or budget_value>=s.review_budget_threshold_credits;

  insert into public.ad_campaigns(
    product_code,owner_kind,owner_company_id,owner_user_id,created_by,
    subject_type,subject_id,name,objective,placements,
    target_countries,target_cities,target_sectors,target_categories,target_keywords,
    budget_credits,unit_price_credits,status,review_status,starts_at,ends_at
  ) values(
    p.code,p_owner_kind,case when p_owner_kind='company' then c else null end,
    case when p_owner_kind='person' then auth.uid() else null end,auth.uid(),
    p_subject_type,p_subject_id,trim(p_name),p_objective,
    array(select distinct x from unnest(p_placements) x order by x),
    coalesce(p_target_countries,'{}'::text[]),coalesce(p_target_cities,'{}'::text[]),
    coalesce(p_target_sectors,'{}'::text[]),coalesce(p_target_categories,'{}'::text[]),
    coalesce(p_target_keywords,'{}'::text[]),budget_value,p.base_credits,
    case when needs_review then 'pending_review' else 'draft' end,
    case when needs_review then 'pending' else 'not_required' end,
    clock_timestamp(),clock_timestamp()+p_days*interval '1 day'
  ) returning id into v;

  if not needs_review then perform public.ad_fund_campaign(v); end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'ad_campaign_created','ad_campaign',v,jsonb_build_object(
    'product',p.code,'owner_kind',p_owner_kind,'subject_type',p_subject_type,
    'budget_credits',budget_value,'review_required',needs_review
  ));

  return v;
end $$;

create or replace function public.set_ad_campaign_state(p_campaign uuid,p_action text)
returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  c public.ad_campaigns;
  p public.advertising_products;
  s public.advertising_settings;
  refund_value integer:=0;
  new_balance integer;
  elapsed_fraction numeric;
  earned_fixed integer;
begin
  if not public.ad_campaign_owner_allowed(p_campaign) then raise exception 'not authorized'; end if;
  select * into c from public.ad_campaigns where id=p_campaign for update;
  select * into p from public.advertising_products where code=c.product_code;
  select * into s from public.advertising_settings where id=1;

  if p_action='pause' then
    if c.status<>'active' then raise exception 'campaign is not active'; end if;
    update public.ad_campaigns set status='paused',updated_at=clock_timestamp() where id=c.id;
    return 0;
  elsif p_action='resume' then
    if c.status<>'paused' or c.ends_at<=clock_timestamp() then raise exception 'campaign cannot be resumed'; end if;
    update public.ad_campaigns set status='active',updated_at=clock_timestamp() where id=c.id;
    return 0;
  elsif p_action<>'cancel' then
    raise exception 'invalid campaign action';
  end if;

  if c.status in ('cancelled','completed','rejected') then raise exception 'campaign already closed'; end if;

  if s.mode='commercial' and c.charged_credits>0 and c.status in ('active','paused') then
    if p.billing_model='qualified_click' then
      refund_value:=greatest(0,c.charged_credits-c.spent_credits-c.refunded_credits);
    else
      elapsed_fraction:=least(1,greatest(0,
        extract(epoch from (clock_timestamp()-c.starts_at))
        / nullif(extract(epoch from (c.ends_at-c.starts_at)),0)
      ));
      earned_fixed:=least(c.charged_credits,greatest(0,ceil(c.charged_credits*elapsed_fraction)::integer));
      refund_value:=greatest(0,c.charged_credits-greatest(c.spent_credits,earned_fixed)-c.refunded_credits);
    end if;

    if refund_value>0 then
      if c.owner_kind='company' then
        update public.company_credit_wallets
        set balance_credits=balance_credits+refund_value,updated_at=clock_timestamp()
        where company_id=c.owner_company_id returning balance_credits into new_balance;
        insert into public.company_credit_ledger(
          company_id,actor_user_id,delta_credits,balance_after,reason_code,note
        ) values(
          c.owner_company_id,auth.uid(),refund_value,new_balance,'advertising_refund',
          'Kullanılmayan reklam Credit iadesi · '||c.name||' · '||c.id::text
        );
      else
        update public.personal_credit_wallets
        set balance_credits=balance_credits+refund_value,updated_at=clock_timestamp()
        where user_id=c.owner_user_id returning balance_credits into new_balance;
        insert into public.personal_credit_ledger(
          user_id,delta_credits,balance_after,reason_code,reference_type,reference_id,note
        ) values(
          c.owner_user_id,refund_value,new_balance,'advertising_refund','ad_campaign',c.id::text,
          'Kullanılmayan reklam Credit iadesi · '||c.name
        );
      end if;
    end if;
  end if;

  update public.ad_campaigns
  set status='cancelled',refunded_credits=refunded_credits+refund_value,updated_at=clock_timestamp()
  where id=c.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'ad_campaign_cancelled','ad_campaign',c.id,jsonb_build_object('refund_credits',refund_value));
  return refund_value;
end $$;

create or replace function public.admin_review_ad_campaign(p_campaign uuid,p_decision text,p_note text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare c public.ad_campaigns;
begin
  if not public.platform_has_permission('advertising.manage') then raise exception 'not authorized'; end if;
  if p_decision not in ('approve','reject') or char_length(coalesce(p_note,''))>2000 then raise exception 'invalid review'; end if;
  select * into c from public.ad_campaigns where id=p_campaign for update;
  if c.id is null or c.status<>'pending_review' or c.review_status<>'pending' then raise exception 'campaign not awaiting review'; end if;

  if p_decision='reject' then
    update public.ad_campaigns
    set status='rejected',review_status='rejected',review_note=nullif(trim(coalesce(p_note,'')),''),
      reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=c.id;
  else
    update public.ad_campaigns
    set status='draft',review_status='approved',review_note=nullif(trim(coalesce(p_note,'')),''),
      reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=c.id;
    perform public.ad_fund_campaign(c.id);
  end if;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(c.created_by,'advertising_review',
    case when p_decision='approve' then 'Reklam kampanyanız onaylandı' else 'Reklam kampanyanız onaylanmadı' end,
    case when p_decision='approve' then c.name||' yayına alındı.' else c.name||' için yönetim incelemesi tamamlandı.' end,
    'ad_campaign',c.id);

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'ad_campaign_reviewed','ad_campaign',c.id,jsonb_build_object('decision',p_decision,'note',p_note));
end $$;

create or replace function public.record_ad_event(
  p_campaign uuid,p_event_type text,p_surface text,p_metadata jsonb default '{}'::jsonb
) returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  c public.ad_campaigns;
  p public.advertising_products;
  s public.advertising_settings;
  viewer_city_value text;
  viewer_country_value text;
  viewer_sector_value text;
  bucket text;
  dedupe text;
  actual_charge integer:=0;
  nominal_charge integer:=0;
  inserted_id uuid;
begin
  if auth.uid() is null or not public.is_active_user() then return false; end if;
  if p_event_type not in ('impression','qualified_click','profile_view','save','connect','offer','accept','application','transaction')
     or p_surface not in ('discover','feed','search','work','direct','transaction')
  then return false; end if;

  select * into c from public.ad_campaigns where id=p_campaign for update;
  if c.id is null or c.status<>'active' or c.starts_at>clock_timestamp() or c.ends_at<=clock_timestamp() then return false; end if;
  if c.owner_user_id=auth.uid() then return false; end if;
  if c.owner_company_id is not null and public.is_company_member(c.owner_company_id) then return false; end if;

  select * into p from public.advertising_products where code=c.product_code and is_active;
  select * into s from public.advertising_settings where id=1;

  select coalesce(pp.city,co.city),coalesce(pp.country,'TÜRKİYE'),co.sector
  into viewer_city_value,viewer_country_value,viewer_sector_value
  from public.profiles pr
  left join public.professional_profiles pp on pp.user_id=pr.id
  left join public.company_members cm on cm.user_id=pr.id
  left join public.companies co on co.id=cm.company_id
  where pr.id=auth.uid()
  limit 1;

  bucket:=case when p_event_type='impression'
    then to_char(clock_timestamp(),'YYYYMMDDHH24') else to_char(clock_timestamp(),'YYYYMMDD') end;
  dedupe:=md5(c.id::text||':'||auth.uid()::text||':'||p_event_type||':'||p_surface||':'||bucket);

  if p.billing_model='qualified_click' and p_event_type='qualified_click' then
    nominal_charge:=least(c.unit_price_credits,greatest(0,c.budget_credits-c.nominal_spent_credits));
    if s.mode='commercial' then
      actual_charge:=least(c.unit_price_credits,greatest(0,c.charged_credits-c.spent_credits-c.refunded_credits));
    end if;
  end if;

  insert into public.ad_events(
    campaign_id,viewer_user_id,event_type,surface,charged_credits,
    viewer_city,viewer_country,viewer_sector,dedupe_key,metadata
  ) values(
    c.id,auth.uid(),p_event_type,p_surface,actual_charge,
    viewer_city_value,viewer_country_value,viewer_sector_value,dedupe,coalesce(p_metadata,'{}'::jsonb)
  )
  on conflict(dedupe_key) do nothing
  returning id into inserted_id;

  if inserted_id is null then return false; end if;

  if nominal_charge>0 or actual_charge>0 then
    update public.ad_campaigns
    set spent_credits=least(charged_credits,spent_credits+actual_charge),
        nominal_spent_credits=least(budget_credits,nominal_spent_credits+nominal_charge),
        status=case
          when s.mode='commercial' and charged_credits>0 and spent_credits+actual_charge>=charged_credits then 'completed'
          when s.mode='preview' and nominal_spent_credits+nominal_charge>=budget_credits then 'completed'
          else status end,
        updated_at=clock_timestamp()
    where id=c.id;
  end if;
  return true;
end $$;

create or replace function public.my_ad_campaign_metrics(p_campaign uuid)
returns table(
  impressions bigint,qualified_clicks bigint,profile_views bigint,saves bigint,connects bigint,
  offers bigint,accepts bigint,applications bigint,transactions bigint
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not public.ad_campaign_owner_allowed(p_campaign) then raise exception 'not authorized'; end if;
  return query select
    count(*) filter(where e.event_type='impression'),
    count(*) filter(where e.event_type='qualified_click'),
    count(*) filter(where e.event_type='profile_view'),
    count(*) filter(where e.event_type='save'),
    count(*) filter(where e.event_type='connect'),
    count(*) filter(where e.event_type='offer'),
    count(*) filter(where e.event_type='accept'),
    count(*) filter(where e.event_type='application'),
    count(*) filter(where e.event_type='transaction')
  from public.ad_events e where e.campaign_id=p_campaign;
end $$;

create or replace function public.public_active_ad_slots(
  p_surface text,p_limit integer default 6,p_query text default null
) returns table(
  campaign_id uuid,product_code text,sponsor_label text,subject_type text,subject_id uuid,
  title text,subtitle text,city text,advertiser_name text,action_path text,rank_score numeric
)
language plpgsql stable security definer
set search_path=public
as $$
declare cap integer;
declare floor_score integer;
begin
  if p_surface not in ('discover','feed','search','work') then raise exception 'invalid advertising surface'; end if;
  select frequency_cap_daily,quality_floor into cap,floor_score from public.advertising_settings where id=1;

  return query
  with viewer as (
    select coalesce(pp.city,co.city) city,coalesce(pp.country,'TÜRKİYE') country,co.sector sector
    from public.profiles pr
    left join public.professional_profiles pp on pp.user_id=pr.id
    left join public.company_members cm on cm.user_id=pr.id
    left join public.companies co on co.id=cm.company_id
    where pr.id=auth.uid() limit 1
  ), subjects as (
    select 'market_post'::text subject_type,m.id subject_id,m.title,
      concat_ws(' · ',m.category,m.kind)::text subtitle,m.city,co.name advertiser_name,
      ('/firsatlar/'||m.id::text)::text action_path
    from public.market_posts m join public.companies co on co.id=m.company_id where m.status='active'
    union all
    select 'content_post',p.id,p.title,p.author_name,null::text,p.author_name,('/akis?post='||p.id::text)::text
    from public.content_posts p where p.status='published'
    union all
    select 'job_posting',j.id,j.title,j.category,j.city,co.name,('/work/jobs/'||j.id::text)::text
    from public.job_postings j join public.companies co on co.id=j.company_id where j.status='published'
    union all
    select 'company',co.id,co.name,co.sector,co.city,co.name,('/sirket/'||co.id::text)::text
    from public.companies co where co.is_active
    union all
    select 'professional_profile',pp.user_id,pr.full_name,pp.headline,pp.city,pr.full_name,
      ('/work/professionals/'||pp.user_id::text)::text
    from public.professional_profiles pp join public.profiles pr on pr.id=pp.user_id and pr.is_active
  )
  select c.id,c.product_code,
    case when c.product_code='boost' then 'Öne Çıkan' else 'Sponsorlu' end,
    c.subject_type,c.subject_id,su.title,su.subtitle,su.city,su.advertiser_name,su.action_path,
    (c.quality_score
      +case when cardinality(c.target_cities)>0 and exists(select 1 from viewer v,unnest(c.target_cities) x where lower(x)=lower(coalesce(v.city,''))) then 12 else 0 end
      +case when cardinality(c.target_countries)>0 and exists(select 1 from viewer v,unnest(c.target_countries) x where lower(x)=lower(coalesce(v.country,''))) then 12 else 0 end
      +case when cardinality(c.target_sectors)>0 and exists(select 1 from viewer v,unnest(c.target_sectors) x where lower(x)=lower(coalesce(v.sector,''))) then 16 else 0 end
      +least(15,c.unit_price_credits))::numeric
  from public.ad_campaigns c
  join public.advertising_products ap on ap.code=c.product_code and ap.is_active
  join subjects su on su.subject_type=c.subject_type and su.subject_id=c.subject_id
  where c.status='active' and c.starts_at<=clock_timestamp() and c.ends_at>clock_timestamp()
    and p_surface=any(c.placements) and c.quality_score>=floor_score
    and (auth.uid() is null or c.owner_user_id is distinct from auth.uid())
    and (auth.uid() is null or c.owner_company_id is null or not public.is_company_member(c.owner_company_id))
    and (cardinality(c.target_cities)=0
      or exists(select 1 from viewer v,unnest(c.target_cities) x where lower(x)=lower(coalesce(v.city,''))))
    and (cardinality(c.target_countries)=0
      or exists(select 1 from viewer v,unnest(c.target_countries) x where lower(x)=lower(coalesce(v.country,''))))
    and (cardinality(c.target_sectors)=0
      or exists(select 1 from viewer v,unnest(c.target_sectors) x where lower(x)=lower(coalesce(v.sector,''))))
    and (p_query is null or trim(p_query)='' or cardinality(c.target_keywords)=0
      or exists(select 1 from unnest(c.target_keywords) x where lower(trim(p_query)) like '%'||lower(x)||'%'))
    and (auth.uid() is null or (select count(*) from public.ad_events e
      where e.campaign_id=c.id and e.viewer_user_id=auth.uid() and e.event_type='impression'
      and e.created_at>=date_trunc('day',clock_timestamp()))<cap)
  order by 11 desc,c.created_at desc
  limit least(greatest(coalesce(p_limit,6),1),20);
end $$;

create or replace function public.public_company_profile(p_company uuid)
returns table(id uuid,name text,city text,sector text,website text)
language sql stable security definer set search_path=public
as $$
  select c.id,c.name,c.city,c.sector,c.website from public.companies c where c.id=p_company and c.is_active
$$;

create or replace function public.public_professional_profile(p_user uuid)
returns table(
  user_id uuid,full_name text,headline text,city text,country text,summary text,skills text[],
  experience_years integer,open_to_work boolean,remote_ok boolean,portfolio_url text,linkedin_url text
)
language sql stable security definer set search_path=public
as $$
  select pp.user_id,p.full_name,pp.headline,pp.city,pp.country,pp.summary,pp.skills,
    pp.experience_years,pp.open_to_work,pp.remote_ok,pp.portfolio_url,pp.linkedin_url
  from public.professional_profiles pp join public.profiles p on p.id=pp.user_id and p.is_active
  where pp.user_id=p_user
$$;

create or replace function public.admin_advertising_snapshot(p_period text)
returns table(
  campaigns_created bigint,active_campaigns bigint,advertisers bigint,
  budget_credits bigint,charged_credits bigint,spent_credits bigint,refunded_credits bigint,
  impressions bigint,qualified_clicks bigint,connects bigint,offers bigint,applications bigint,
  accepts bigint,transactions bigint
)
language plpgsql stable security definer
set search_path=public
as $$
declare since_at timestamptz;
begin
  if not public.platform_has_permission('advertising.view') then raise exception 'not authorized'; end if;
  since_at:=case
    when p_period='day' then date_trunc('day',clock_timestamp())
    when p_period='month' then date_trunc('month',clock_timestamp())
    when p_period='year' then date_trunc('year',clock_timestamp())
    else '1970-01-01'::timestamptz end;
  return query select
    (select count(*) from public.ad_campaigns c where c.created_at>=since_at),
    (select count(*) from public.ad_campaigns c where c.status='active' and c.starts_at<=clock_timestamp() and c.ends_at>clock_timestamp()),
    (select count(distinct coalesce(c.owner_company_id::text,c.owner_user_id::text)) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(c.budget_credits),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(c.charged_credits),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(c.spent_credits),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select coalesce(sum(c.refunded_credits),0) from public.ad_campaigns c where c.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='impression' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='qualified_click' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='connect' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='offer' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='application' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='accept' and e.created_at>=since_at),
    (select count(*) from public.ad_events e where e.event_type='transaction' and e.created_at>=since_at);
end $$;

create or replace function public.admin_update_advertising_settings(
  p_mode text,p_sponsored_share integer,p_frequency_cap integer,p_review_threshold integer,
  p_quality_floor integer,p_attribution_days integer,p_max_active integer
) returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.platform_has_permission('advertising.manage') then raise exception 'not authorized'; end if;
  if p_mode not in ('preview','commercial') or p_sponsored_share not between 1 and 30
     or p_frequency_cap not between 1 and 20 or p_review_threshold not between 1 and 10000000
     or p_quality_floor not between 0 and 100 or p_attribution_days not between 1 and 90
     or p_max_active not between 1 and 100 then raise exception 'invalid advertising settings'; end if;
  update public.advertising_settings set
    mode=p_mode,sponsored_share_percent=p_sponsored_share,frequency_cap_daily=p_frequency_cap,
    review_budget_threshold_credits=p_review_threshold,quality_floor=p_quality_floor,
    attribution_days=p_attribution_days,max_active_campaigns_per_owner=p_max_active,
    updated_at=clock_timestamp(),updated_by=auth.uid()
  where id=1;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'advertising_settings_updated','advertising_settings',null,jsonb_build_object(
    'mode',p_mode,'sponsored_share_percent',p_sponsored_share,'frequency_cap_daily',p_frequency_cap,
    'review_threshold',p_review_threshold,'quality_floor',p_quality_floor));
end $$;

create or replace function public.admin_update_advertising_product(
  p_code text,p_base_credits integer,p_min_budget integer,p_max_budget integer,
  p_min_days integer,p_max_days integer,p_requires_review boolean,p_is_active boolean
) returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.platform_has_permission('advertising.manage') then raise exception 'not authorized'; end if;
  update public.advertising_products set
    base_credits=p_base_credits,min_budget_credits=p_min_budget,max_budget_credits=p_max_budget,
    min_days=p_min_days,max_days=p_max_days,requires_review=p_requires_review,is_active=p_is_active,
    updated_at=clock_timestamp()
  where code=p_code and p_base_credits between 1 and 1000000
    and p_min_budget between 1 and p_max_budget and p_max_budget<=10000000
    and p_min_days between 1 and p_max_days and p_max_days<=365;
  if not found then raise exception 'invalid advertising product update'; end if;
end $$;

create or replace function public.admin_record_personal_credit_purchase(
  p_user uuid,p_credits integer,p_amount numeric,p_currency text,p_note text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare new_balance integer; revenue_id uuid;
begin
  if not public.platform_has_any_permission(array['advertising.manage','billing.manage']) then raise exception 'not authorized'; end if;
  if p_credits not between 1 and 10000000 or p_amount<=0 or p_amount>=1000000000000
     or upper(trim(coalesce(p_currency,''))) !~ '^[A-Z]{3}$' or char_length(coalesce(p_note,''))>1000
  then raise exception 'invalid personal credit purchase'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_user and p.is_active) then raise exception 'active user required'; end if;

  insert into public.personal_credit_wallets(user_id,balance_credits)
  values(p_user,p_credits)
  on conflict(user_id) do update
    set balance_credits=personal_credit_wallets.balance_credits+p_credits,updated_at=clock_timestamp()
  returning balance_credits into new_balance;

  insert into public.personal_credit_ledger(user_id,delta_credits,balance_after,reason_code,reference_type,note)
  values(p_user,p_credits,new_balance,'purchase','credit_purchase',nullif(trim(coalesce(p_note,'')),''));

  insert into public.platform_revenue_events(
    company_id,user_id,revenue_type,amount,currency,description,recorded_by,occurred_at
  ) values(
    null,p_user,'credit_purchase',p_amount,upper(trim(p_currency)),
    coalesce(nullif(trim(coalesce(p_note,'')),''),'Kişisel WEONDU Credit satışı'),auth.uid(),clock_timestamp()
  ) returning id into revenue_id;
  return revenue_id;
end $$;

create or replace function public.owner_set_platform_admin_access(
  p_user uuid,p_permissions text[],p_active boolean,p_expires_at timestamptz,p_note text
) returns void
language plpgsql security definer set search_path=public
as $$
declare
  allowed constant text[]:=array[
    'dashboard.view','approvals.view','approvals.manage','reports.view','reports.financial','reports.manage',
    'billing.view','billing.manage','users.view','users.manage','compliance.view','compliance.manage',
    'messages.view','messages.reply','audit.view','trade.view','trade.manage','operations.view','operations.manage',
    'advertising.view','advertising.manage','system.view','system.manage'
  ];
  old_row public.platform_admin_members;
begin
  if not public.platform_owner() then raise exception 'owner access required'; end if;
  if p_user=auth.uid() then raise exception 'owner access cannot be delegated to self'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active) then raise exception 'active user required'; end if;
  if exists(select 1 from public.profiles where id=p_user and role='admin') then raise exception 'owner accounts are not delegated accounts'; end if;
  if cardinality(coalesce(p_permissions,'{}'::text[]))<1 then raise exception 'at least one permission required'; end if;
  if exists(select 1 from unnest(p_permissions) x where not (x=any(allowed))) then raise exception 'invalid platform permission'; end if;
  if p_expires_at is not null and p_expires_at<=clock_timestamp() and p_active then raise exception 'active access expiry must be in the future'; end if;
  if char_length(coalesce(p_note,''))>1000 then raise exception 'note too long'; end if;

  select * into old_row from public.platform_admin_members where user_id=p_user;
  insert into public.platform_admin_members(user_id,permissions,active,expires_at,note,assigned_by,updated_at)
  values(p_user,array(select distinct x from unnest(p_permissions) x order by x),p_active,p_expires_at,
    nullif(trim(coalesce(p_note,'')),''),auth.uid(),clock_timestamp())
  on conflict(user_id) do update set
    permissions=excluded.permissions,active=excluded.active,expires_at=excluded.expires_at,note=excluded.note,
    assigned_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_admin_access_updated','profile',p_user,jsonb_build_object(
    'old_permissions',coalesce(to_jsonb(old_row.permissions),'[]'::jsonb),
    'new_permissions',to_jsonb(p_permissions),'old_active',old_row.active,'new_active',p_active,
    'old_expires_at',old_row.expires_at,'new_expires_at',p_expires_at));
end $$;

drop policy if exists profiles_platform_admin_read on public.profiles;
create policy profiles_platform_admin_read on public.profiles for select to authenticated using(
  public.platform_has_any_permission(array['users.view','messages.view','approvals.view','reports.view','billing.view','advertising.view'])
);

drop policy if exists companies_platform_admin_read on public.companies;
create policy companies_platform_admin_read on public.companies for select to authenticated using(
  public.platform_has_any_permission(array[
    'dashboard.view','approvals.view','reports.view','billing.view','compliance.view','messages.view',
    'trade.view','operations.view','advertising.view'
  ])
);

revoke execute on function public.ad_subject_owned(text,uuid,uuid,text,uuid),
  public.ad_campaign_owner_allowed(uuid),public.ad_fund_campaign(uuid) from public,anon,authenticated;

revoke execute on function public.create_ad_campaign(text,text,text,uuid,text,text,text[],integer,integer,text[],text[],text[],text[],text[]),
  public.set_ad_campaign_state(uuid,text),public.admin_review_ad_campaign(uuid,text,text),
  public.record_ad_event(uuid,text,text,jsonb),public.my_ad_campaign_metrics(uuid),
  public.public_active_ad_slots(text,integer,text),public.public_company_profile(uuid),
  public.public_professional_profile(uuid),public.admin_advertising_snapshot(text),
  public.admin_update_advertising_settings(text,integer,integer,integer,integer,integer,integer),
  public.admin_update_advertising_product(text,integer,integer,integer,integer,integer,boolean,boolean),
  public.admin_record_personal_credit_purchase(uuid,integer,numeric,text,text)
from public,anon,authenticated;

grant execute on function public.create_ad_campaign(text,text,text,uuid,text,text,text[],integer,integer,text[],text[],text[],text[],text[]),
  public.set_ad_campaign_state(uuid,text),public.record_ad_event(uuid,text,text,jsonb),
  public.my_ad_campaign_metrics(uuid) to authenticated;

grant execute on function public.public_active_ad_slots(text,integer,text),
  public.public_company_profile(uuid),public.public_professional_profile(uuid) to anon,authenticated;

grant execute on function public.admin_review_ad_campaign(uuid,text,text),public.admin_advertising_snapshot(text),
  public.admin_update_advertising_settings(text,integer,integer,integer,integer,integer,integer),
  public.admin_update_advertising_product(text,integer,integer,integer,integer,integer,boolean,boolean),
  public.admin_record_personal_credit_purchase(uuid,integer,numeric,text,text) to authenticated;

commit;
