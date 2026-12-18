begin;

-- WEONDU Trade Data Layer: HS/GTIP identity + declared trade profile + verified external signals

alter table public.market_posts
  add column if not exists hs_code text,
  add column if not exists origin_country text,
  add column if not exists export_markets text[] not null default '{}'::text[];

alter table public.market_posts drop constraint if exists market_hs_code_format;
alter table public.market_posts add constraint market_hs_code_format
  check(hs_code is null or (hs_code ~ '^[0-9]{4,12}$'));
alter table public.market_posts drop constraint if exists market_origin_country_len;
alter table public.market_posts add constraint market_origin_country_len
  check(origin_country is null or char_length(origin_country) between 2 and 100);
alter table public.market_posts drop constraint if exists market_export_markets_count;
alter table public.market_posts add constraint market_export_markets_count
  check(cardinality(export_markets)<=30);

create index if not exists market_posts_hs_code_status_idx
  on public.market_posts(hs_code,status)
  where hs_code is not null;

alter table public.saved_searches
  add column if not exists hs_code text;

alter table public.saved_searches drop constraint if exists saved_search_hs_code_format;
alter table public.saved_searches add constraint saved_search_hs_code_format
  check(hs_code is null or (hs_code ~ '^[0-9]{4,12}$'));

create table if not exists public.trade_data_sources(
  code text primary key,
  name text not null,
  source_type text not null,
  status text not null default 'planned',
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint trade_data_source_code_format check(code ~ '^[a-z0-9_]{2,50}$'),
  constraint trade_data_source_name_len check(char_length(name) between 2 and 120),
  constraint trade_data_source_type check(source_type in ('manual','licensed_api','public_registry','partner')),
  constraint trade_data_source_status check(status in ('planned','active','paused','retired')),
  constraint trade_data_source_notes_len check(notes is null or char_length(notes)<=2000)
);

insert into public.trade_data_sources(code,name,source_type,status,notes)
values('weondu_manual','WEONDU Manuel Doğrulama','manual','active','Lisanslı dış veri bağlantısı kurulana kadar yalnız doğrulanmış manuel kayıtlar.')
on conflict(code) do nothing;

create table if not exists public.company_trade_signals(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  source_code text not null references public.trade_data_sources(code),
  hs_code text,
  direction text not null,
  partner_country text,
  signal_type text not null,
  signal_strength integer not null default 50,
  evidence_summary text not null,
  source_reference text,
  period_start date,
  period_end date,
  observed_at timestamptz not null default now(),
  expires_at timestamptz,
  status text not null default 'verified',
  raw_payload jsonb not null default '{}'::jsonb,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint company_trade_signal_hs_format check(hs_code is null or hs_code ~ '^[0-9]{4,12}$'),
  constraint company_trade_signal_direction check(direction in ('export','import','both')),
  constraint company_trade_signal_partner_len check(partner_country is null or char_length(partner_country)<=100),
  constraint company_trade_signal_type check(signal_type in ('shipment_activity','market_presence','buyer_supplier_relation','customs_record','registry_record','other')),
  constraint company_trade_signal_strength check(signal_strength between 1 and 100),
  constraint company_trade_signal_evidence_len check(char_length(evidence_summary) between 5 and 2000),
  constraint company_trade_signal_reference_len check(source_reference is null or char_length(source_reference)<=500),
  constraint company_trade_signal_status check(status in ('pending','verified','expired','rejected')),
  constraint company_trade_signal_period check(period_start is null or period_end is null or period_end>=period_start)
);

create index if not exists company_trade_signals_company_idx
  on public.company_trade_signals(company_id,status,observed_at desc);
create index if not exists company_trade_signals_hs_idx
  on public.company_trade_signals(hs_code,status,observed_at desc)
  where hs_code is not null;

alter table public.trade_data_sources enable row level security;
alter table public.company_trade_signals enable row level security;

drop policy if exists trade_data_sources_admin_read on public.trade_data_sources;
create policy trade_data_sources_admin_read on public.trade_data_sources
for select to authenticated using(public.is_admin());

drop policy if exists company_trade_signals_admin_read on public.company_trade_signals;
create policy company_trade_signals_admin_read on public.company_trade_signals
for select to authenticated using(public.is_admin());

revoke all on public.trade_data_sources,public.company_trade_signals from anon,authenticated;
grant select on public.trade_data_sources,public.company_trade_signals to authenticated;

create or replace function public.normalize_hs_code(p_code text)
returns text
language sql immutable set search_path=public
as $$
  select case
    when nullif(regexp_replace(coalesce(p_code,''),'[^0-9]','','g'),'') is null then null
    else regexp_replace(coalesce(p_code,''),'[^0-9]','','g')
  end
$$;

create or replace function public.admin_upsert_trade_data_source(
  p_code text,p_name text,p_source_type text,p_status text,p_notes text
) returns text
language plpgsql security definer set search_path=public
as $$
declare c text;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  c:=lower(trim(coalesce(p_code,'')));
  if c !~ '^[a-z0-9_]{2,50}$'
    or char_length(trim(coalesce(p_name,''))) not between 2 and 120
    or p_source_type not in ('manual','licensed_api','public_registry','partner')
    or p_status not in ('planned','active','paused','retired')
    or char_length(coalesce(p_notes,''))>2000
  then raise exception 'invalid trade data source'; end if;

  insert into public.trade_data_sources(code,name,source_type,status,notes)
  values(c,trim(p_name),p_source_type,p_status,nullif(trim(coalesce(p_notes,'')),''))
  on conflict(code) do update set
    name=excluded.name,source_type=excluded.source_type,status=excluded.status,
    notes=excluded.notes,updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,metadata)
  values(auth.uid(),'trade_data_source_upserted','trade_data_source',
    jsonb_build_object('code',c,'status',p_status,'source_type',p_source_type));
  return c;
end $$;

create or replace function public.admin_upsert_company_trade_signal(
  p_signal uuid,p_company uuid,p_source_code text,p_hs_code text,p_direction text,
  p_partner_country text,p_signal_type text,p_signal_strength integer,p_evidence_summary text,
  p_source_reference text,p_period_start date,p_period_end date,p_observed_at timestamptz,
  p_expires_at timestamptz,p_status text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare v uuid; hs text;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if not exists(select 1 from public.companies where id=p_company and is_active) then raise exception 'company not found'; end if;
  if not exists(select 1 from public.trade_data_sources where code=p_source_code and status in ('active','planned')) then
    raise exception 'trade data source not available';
  end if;
  hs:=public.normalize_hs_code(p_hs_code);
  if hs is not null and char_length(hs) not between 4 and 12 then raise exception 'invalid HS/GTIP code'; end if;
  if p_direction not in ('export','import','both')
    or p_signal_type not in ('shipment_activity','market_presence','buyer_supplier_relation','customs_record','registry_record','other')
    or p_signal_strength not between 1 and 100
    or char_length(trim(coalesce(p_evidence_summary,''))) not between 5 and 2000
    or char_length(coalesce(p_partner_country,''))>100
    or char_length(coalesce(p_source_reference,''))>500
    or p_status not in ('pending','verified','expired','rejected')
    or (p_period_start is not null and p_period_end is not null and p_period_end<p_period_start)
  then raise exception 'invalid trade signal'; end if;

  if p_signal is null then
    insert into public.company_trade_signals(
      company_id,source_code,hs_code,direction,partner_country,signal_type,signal_strength,
      evidence_summary,source_reference,period_start,period_end,observed_at,expires_at,status,created_by
    ) values(
      p_company,p_source_code,hs,p_direction,nullif(trim(coalesce(p_partner_country,'')),''),
      p_signal_type,p_signal_strength,trim(p_evidence_summary),nullif(trim(coalesce(p_source_reference,'')),''),
      p_period_start,p_period_end,coalesce(p_observed_at,clock_timestamp()),p_expires_at,p_status,auth.uid()
    ) returning id into v;
  else
    update public.company_trade_signals set
      company_id=p_company,source_code=p_source_code,hs_code=hs,direction=p_direction,
      partner_country=nullif(trim(coalesce(p_partner_country,'')),''),
      signal_type=p_signal_type,signal_strength=p_signal_strength,
      evidence_summary=trim(p_evidence_summary),
      source_reference=nullif(trim(coalesce(p_source_reference,'')),''),
      period_start=p_period_start,period_end=p_period_end,
      observed_at=coalesce(p_observed_at,observed_at),expires_at=p_expires_at,status=p_status,
      updated_at=clock_timestamp()
    where id=p_signal
    returning id into v;
    if v is null then raise exception 'trade signal not found'; end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_trade_signal_upserted','company_trade_signal',v,
    jsonb_build_object('company_id',p_company,'source_code',p_source_code,'hs_code',hs,'status',p_status));
  return v;
end $$;

create or replace function public.market_post_trade_snapshot(p_post uuid)
returns table(
  hs_code text,origin_country text,export_markets text[],target_markets text[],
  verified_signal_count integer,recent_export_signal boolean,verified_partner_countries text[],
  strongest_signal integer,last_verified_at timestamptz
)
language plpgsql stable security definer set search_path=public
as $$
declare p public.market_posts;
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  select * into p from public.market_posts
  where id=p_post and status in ('active','matched','completed');
  if p.id is null then raise exception 'post not available'; end if;

  return query
  select
    p.hs_code,p.origin_country,coalesce(p.export_markets,'{}'::text[]),coalesce(p.target_markets,'{}'::text[]),
    count(s.id)::integer,
    coalesce(bool_or(s.direction in ('export','both') and s.observed_at>=clock_timestamp()-interval '24 months'),false),
    coalesce(array_agg(distinct s.partner_country) filter(where s.partner_country is not null),'{}'::text[]),
    coalesce(max(s.signal_strength),0)::integer,
    max(s.observed_at)
  from public.company_trade_signals s
  where s.company_id=p.company_id
    and s.status='verified'
    and (s.expires_at is null or s.expires_at>clock_timestamp())
    and (
      p.hs_code is null or s.hs_code is null
      or s.hs_code=p.hs_code
      or (char_length(s.hs_code)>=6 and char_length(p.hs_code)>=6 and left(s.hs_code,6)=left(p.hs_code,6))
    );
end $$;

-- v6 reuses the validated v5 creation path and then attaches normalized trade data.
create or replace function public.create_market_post_v6(
  p_kind text,p_category text,p_title text,p_description text,p_technical_requirements text,
  p_quantity numeric,p_unit text,p_city text,p_country text,p_delivery_date date,p_offer_deadline date,
  p_presentation_type text,p_commercial_model text,p_price numeric,p_currency text,
  p_budget_min numeric,p_budget_max numeric,p_minimum_order numeric,p_minimum_order_unit text,
  p_lead_time_days integer,p_target_markets text[],p_verification_note text,
  p_hs_code text,p_origin_country text,p_export_markets text[],
  p_media_paths text[],p_media_types text[]
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  v uuid; hs text; exports text[];
begin
  hs:=public.normalize_hs_code(p_hs_code);
  exports:=coalesce(array(
    select distinct trim(x)
    from unnest(coalesce(p_export_markets,'{}'::text[])) x
    where trim(x)<>''
    limit 30
  ),'{}'::text[]);

  if hs is not null and char_length(hs) not between 4 and 12 then raise exception 'invalid HS/GTIP code'; end if;
  if char_length(coalesce(p_origin_country,''))>100
    or exists(select 1 from unnest(exports) x where char_length(x)>100)
  then raise exception 'invalid trade data'; end if;

  v:=public.create_market_post_v5(
    p_kind,p_category,p_title,p_description,p_technical_requirements,
    p_quantity,p_unit,p_city,p_country,p_delivery_date,p_offer_deadline,
    p_presentation_type,p_commercial_model,p_price,p_currency,p_budget_min,p_budget_max,
    p_minimum_order,p_minimum_order_unit,p_lead_time_days,p_target_markets,p_verification_note,
    p_media_paths,p_media_types
  );

  update public.market_posts set
    hs_code=case when p_kind in ('goods_demand','goods_supply') then hs else null end,
    origin_country=case when p_kind in ('goods_demand','goods_supply') then nullif(trim(coalesce(p_origin_country,'')),'') else null end,
    export_markets=case when p_kind='goods_supply' then exports else '{}'::text[] end
  where id=v and created_by=auth.uid();

  -- Re-evaluate after HS/GTIP and export fields are attached.
  perform public.match_market_post_to_saved_searches(v);
  return v;
end $$;

-- HS/GTIP-aware saved searches.
create or replace function public.create_saved_search_v3(
  p_name text,p_query text,p_filter_type text,p_category text,p_city text,p_hs_code text,
  p_alert_frequency text,p_min_match_score integer
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; v uuid; p record; score integer; why jsonb; hs text;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  hs:=public.normalize_hs_code(p_hs_code);
  if hs is not null and char_length(hs) not between 4 and 12 then raise exception 'invalid HS/GTIP code'; end if;

  if p_name is null or char_length(trim(p_name)) not between 2 and 120
    or char_length(coalesce(p_query,''))>300
    or p_filter_type not in ('all','demand','supply','goods','services','servis','kirala','devir')
    or char_length(coalesce(p_category,''))>120
    or char_length(coalesce(p_city,''))>100
    or p_alert_frequency not in ('instant','daily','weekly')
    or p_min_match_score not between 40 and 95
  then raise exception 'invalid saved search'; end if;

  insert into public.saved_searches(
    company_id,created_by,name,query_text,filter_type,category,city,hs_code,alert_frequency,min_match_score
  ) values(
    c,auth.uid(),trim(p_name),nullif(trim(coalesce(p_query,'')),''),
    p_filter_type,nullif(trim(coalesce(p_category,'')),''),
    nullif(trim(coalesce(p_city,'')),''),hs,p_alert_frequency,p_min_match_score
  ) returning id into v;

  if p_filter_type in ('all','demand','supply','goods','services') then
    for p in
      select id from public.market_posts
      where status='active' and company_id<>c
        and published_at>=clock_timestamp()-interval '30 days'
      order by published_at desc limit 250
    loop
      select e.match_score,e.reasons into score,why from public.evaluate_saved_search_match(v,p.id) e;
      if coalesce(score,0)>=p_min_match_score then
        insert into public.opportunity_alert_matches(saved_search_id,company_id,post_id,match_score,reasons)
        values(v,c,p.id,score,coalesce(why,'[]'::jsonb))
        on conflict(saved_search_id,post_id) do nothing;
      end if;
    end loop;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'saved_search_created','saved_search',v,jsonb_build_object(
    'filter_type',p_filter_type,'hs_code',hs,'alert_frequency',p_alert_frequency,'min_match_score',p_min_match_score
  ));
  return v;
end $$;

-- Upgrade alert scoring with HS/GTIP as a high-confidence product identity signal.
create or replace function public.evaluate_saved_search_match(p_search uuid,p_post uuid)
returns table(match_score integer,reasons jsonb)
language plpgsql stable security definer set search_path=public
as $$
declare
  s public.saved_searches;
  p public.market_posts;
  filter_score integer:=0;
  query_score integer:=0;
  category_score integer:=0;
  city_score integer:=0;
  hs_score integer:=0;
  token_count integer:=0;
  matched_count integer:=0;
  haystack text;
  reason_list jsonb:='[]'::jsonb;
begin
  select * into s from public.saved_searches where id=p_search and is_active;
  select * into p from public.market_posts where id=p_post and status='active';
  if s.id is null or p.id is null or s.company_id=p.company_id then
    return query select 0,'[]'::jsonb; return;
  end if;

  if not public.saved_search_filter_matches(s.filter_type,p.kind) then
    return query select 0,'[]'::jsonb; return;
  end if;
  filter_score:=20;
  reason_list:=reason_list||jsonb_build_array(jsonb_build_object('code','type','label','Tür eşleşiyor','points',filter_score));

  if s.hs_code is not null then
    if p.hs_code=s.hs_code then hs_score:=30;
    elsif p.hs_code is not null and char_length(p.hs_code)>=6 and char_length(s.hs_code)>=6
      and left(p.hs_code,6)=left(s.hs_code,6) then hs_score:=24;
    elsif p.hs_code is not null and left(p.hs_code,4)=left(s.hs_code,4) then hs_score:=14;
    else
      return query select 0,'[]'::jsonb; return;
    end if;
    reason_list:=reason_list||jsonb_build_array(jsonb_build_object(
      'code','hs_code','label','HS/GTİP ürün kimliği eşleşiyor','points',hs_score
    ));
  end if;

  haystack:=lower(concat_ws(' ',
    p.title,p.category,p.description,p.technical_requirements,p.city,p.country,p.hs_code,p.origin_country,
    array_to_string(coalesce(p.target_markets,'{}'::text[]),' '),
    array_to_string(coalesce(p.export_markets,'{}'::text[]),' ')
  ));

  if nullif(trim(coalesce(s.query_text,'')),'') is not null then
    select count(*)::integer,
           count(*) filter(where haystack like '%'||token||'%')::integer
    into token_count,matched_count
    from (
      select distinct token
      from regexp_split_to_table(
        regexp_replace(lower(s.query_text),'[^[:alnum:]çğıöşü]+',' ','g'),
        '\s+'
      ) token
      where char_length(token)>=2
      limit 12
    ) q;

    if token_count>0 then
      query_score:=round(30.0*matched_count/token_count)::integer;
      if query_score>0 then
        reason_list:=reason_list||jsonb_build_array(jsonb_build_object(
          'code','keywords','label',matched_count||'/'||token_count||' arama terimi eşleşiyor','points',query_score
        ));
      end if;
    end if;
  else
    query_score:=10;
  end if;

  if nullif(trim(coalesce(s.category,'')),'') is not null then
    if lower(p.category)=lower(trim(s.category)) then category_score:=15;
    elsif lower(p.category) like '%'||lower(trim(s.category))||'%'
       or lower(trim(s.category)) like '%'||lower(p.category)||'%' then category_score:=9;
    end if;
    if category_score>0 then
      reason_list:=reason_list||jsonb_build_array(jsonb_build_object('code','category','label','Kategori eşleşiyor','points',category_score));
    end if;
  else
    category_score:=5;
  end if;

  if nullif(trim(coalesce(s.city,'')),'') is not null then
    if lower(p.city)=lower(trim(s.city)) then city_score:=5; end if;
    if city_score>0 then
      reason_list:=reason_list||jsonb_build_array(jsonb_build_object('code','city','label','Şehir eşleşiyor','points',city_score));
    end if;
  else
    city_score:=5;
  end if;

  return query select least(filter_score+query_score+category_score+city_score+hs_score,100),reason_list;
end $$;

-- Sourcing candidates gain HS/GTIP and verified trade evidence without changing the public RPC shape.
create or replace function public.sourcing_project_candidates(p_project uuid,p_limit integer default 50)
returns table(
  candidate_post_id uuid,kind text,category text,title text,description text,quantity numeric,unit text,
  city text,delivery_date date,offer_deadline date,published_at timestamptz,relevance_score integer
)
language plpgsql stable security definer set search_path=public
as $$
declare pr public.sourcing_projects; src_hs text;
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null or not public.is_company_member(pr.company_id) then raise exception 'not authorized'; end if;
  if pr.source_post_id is not null then
    select hs_code into src_hs from public.market_posts where id=pr.source_post_id;
  end if;

  return query
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at,
    (
      case when pr.category is not null and lower(p.category)=lower(pr.category) then 35
           when pr.category is not null and lower(p.category) like '%'||lower(pr.category)||'%' then 22 else 0 end
      + case when pr.city is not null and lower(p.city)=lower(pr.city) then 15 else 0 end
      + case when pr.query_text is not null and lower(p.title) like '%'||lower(pr.query_text)||'%' then 25 else 0 end
      + case when pr.query_text is not null and lower(p.description) like '%'||lower(pr.query_text)||'%' then 8 else 0 end
      + case when src_hs is not null and p.hs_code=src_hs then 25
             when src_hs is not null and p.hs_code is not null
               and char_length(src_hs)>=6 and char_length(p.hs_code)>=6
               and left(src_hs,6)=left(p.hs_code,6) then 16
             else 0 end
      + case when exists(
          select 1 from public.company_category_verifications cv
          where cv.company_id=p.company_id and cv.status='verified'
            and (cv.expires_at is null or cv.expires_at>clock_timestamp())
            and (
              cv.category_key=lower(regexp_replace(trim(p.category),'\s+',' ','g'))
              or lower(p.category) like '%'||cv.category_key||'%'
              or cv.category_key like '%'||lower(p.category)||'%'
            )
        ) then 12 else 0 end
      + case when exists(
          select 1 from public.company_trade_signals ts
          where ts.company_id=p.company_id and ts.status='verified'
            and ts.direction in ('export','both')
            and (ts.expires_at is null or ts.expires_at>clock_timestamp())
            and (
              p.hs_code is null or ts.hs_code is null or ts.hs_code=p.hs_code
              or (char_length(ts.hs_code)>=6 and char_length(p.hs_code)>=6 and left(ts.hs_code,6)=left(p.hs_code,6))
            )
        ) then 10 else 0 end
    )::integer as relevance_score
  from public.market_posts p
  where p.status='active' and p.company_id<>pr.company_id and p.kind=pr.target_kind
    and (pr.category is null or lower(p.category) like '%'||lower(pr.category)||'%')
    and (pr.city is null or lower(p.city)=lower(pr.city))
    and (
      pr.query_text is null
      or lower(p.title) like '%'||lower(pr.query_text)||'%'
      or lower(p.description) like '%'||lower(pr.query_text)||'%'
      or lower(p.category) like '%'||lower(pr.query_text)||'%'
    )
  order by relevance_score desc,p.published_at desc
  limit least(greatest(coalesce(p_limit,50),1),100);
end $$;

-- Public detail exposes declared trade fields, never raw provider payloads.
drop function if exists public.public_market_post_detail(uuid);
create function public.public_market_post_detail(p_id uuid)
returns table(
  id uuid,kind text,category text,title text,description text,quantity numeric,unit text,city text,country text,
  delivery_date date,offer_deadline date,published_at timestamptz,
  presentation_type text,commercial_model text,price numeric,currency text,
  minimum_order numeric,minimum_order_unit text,lead_time_days integer,target_markets text[],verification_note text,
  technical_requirements text,budget_min numeric,budget_max numeric,quality_score integer,
  hs_code text,origin_country text,export_markets text[],
  cover_media_path text,cover_media_type text,media jsonb
)
language sql stable security definer set search_path=public as $$
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.country,
         p.delivery_date,p.offer_deadline,p.published_at,p.presentation_type,p.commercial_model,p.price,p.currency,
         p.minimum_order,p.minimum_order_unit,p.lead_time_days,p.target_markets,p.verification_note,
         p.technical_requirements,p.budget_min,p.budget_max,p.quality_score,
         p.hs_code,p.origin_country,p.export_markets,
         p.cover_media_path,p.cover_media_type,
         coalesce((
           select jsonb_agg(jsonb_build_object('path',m.storage_path,'type',m.media_type,'order',m.sort_order) order by m.sort_order)
           from public.market_post_media m where m.post_id=p.id
         ),'[]'::jsonb)
  from public.market_posts p
  where p.id=p_id and p.status='active'
$$;

revoke execute on function public.normalize_hs_code(text),
  public.admin_upsert_trade_data_source(text,text,text,text,text),
  public.admin_upsert_company_trade_signal(uuid,uuid,text,text,text,text,text,integer,text,text,date,date,timestamptz,timestamptz,text),
  public.market_post_trade_snapshot(uuid),
  public.create_market_post_v6(text,text,text,text,text,numeric,text,text,text,date,date,text,text,numeric,text,numeric,numeric,numeric,text,integer,text[],text,text,text,text[],text[],text[]),
  public.create_saved_search_v3(text,text,text,text,text,text,text,integer)
from public,anon;

grant execute on function public.market_post_trade_snapshot(uuid),
  public.create_market_post_v6(text,text,text,text,text,numeric,text,text,text,date,date,text,text,numeric,text,numeric,numeric,numeric,text,integer,text[],text,text,text,text[],text[],text[]),
  public.create_saved_search_v3(text,text,text,text,text,text,text,integer)
to authenticated;

grant execute on function public.admin_upsert_trade_data_source(text,text,text,text,text),
  public.admin_upsert_company_trade_signal(uuid,uuid,text,text,text,text,text,integer,text,text,date,date,timestamptz,timestamptz,text)
to authenticated;

revoke execute on function public.public_market_post_detail(uuid) from public;
grant execute on function public.public_market_post_detail(uuid) to anon,authenticated;

commit;
