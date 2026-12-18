begin;

-- 1) Talep Kalite Puanı + yayın kapısı
alter table public.market_posts
  add column if not exists technical_requirements text,
  add column if not exists budget_min numeric(16,2),
  add column if not exists budget_max numeric(16,2),
  add column if not exists quality_score integer,
  add column if not exists quality_breakdown jsonb not null default '{}'::jsonb;

alter table public.market_posts drop constraint if exists market_technical_requirements_len;
alter table public.market_posts add constraint market_technical_requirements_len
  check(technical_requirements is null or char_length(technical_requirements)<=5000);
alter table public.market_posts drop constraint if exists market_budget_min_positive;
alter table public.market_posts add constraint market_budget_min_positive check(budget_min is null or budget_min>0);
alter table public.market_posts drop constraint if exists market_budget_max_positive;
alter table public.market_posts add constraint market_budget_max_positive check(budget_max is null or budget_max>0);
alter table public.market_posts drop constraint if exists market_budget_order;
alter table public.market_posts add constraint market_budget_order check(budget_min is null or budget_max is null or budget_max>=budget_min);
alter table public.market_posts drop constraint if exists market_quality_score_range;
alter table public.market_posts add constraint market_quality_score_range check(quality_score is null or quality_score between 0 and 100);

create or replace function public.market_request_quality(
  p_kind text,p_category text,p_title text,p_description text,p_technical_requirements text,
  p_quantity numeric,p_unit text,p_delivery_date date,p_offer_deadline date,
  p_budget_min numeric,p_budget_max numeric,p_lead_time_days integer,p_verification_note text,p_media_count integer
) returns table(score integer,breakdown jsonb)
language plpgsql immutable
set search_path=public
as $$
declare
  s integer:=0;
  b jsonb:='{}'::jsonb;
  pts integer;
begin
  if p_kind not in ('goods_demand','service_demand') then
    return query select null::integer,jsonb_build_object('applies',false);
    return;
  end if;

  pts:=case when char_length(trim(coalesce(p_category,'')))>=2 then 10 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('category',pts);

  pts:=case when char_length(trim(coalesce(p_title,'')))>=12 then 10 when char_length(trim(coalesce(p_title,'')))>=3 then 5 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('title',pts);

  pts:=case when char_length(trim(coalesce(p_description,'')))>=120 then 15 when char_length(trim(coalesce(p_description,'')))>=60 then 10 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('description',pts);

  pts:=case when char_length(trim(coalesce(p_technical_requirements,'')))>=40 then 20 when char_length(trim(coalesce(p_technical_requirements,'')))>=15 then 10 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('technical_requirements',pts);

  pts:=case when (p_quantity is not null and char_length(trim(coalesce(p_unit,'')))>0) or (p_kind='service_demand' and p_lead_time_days is not null) then 10 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('scope',pts);

  pts:=case when p_delivery_date is not null then 10 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('delivery',pts);

  pts:=case when p_offer_deadline is not null then 5 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('offer_deadline',pts);

  pts:=case when p_budget_min is not null and p_budget_max is not null and p_budget_max>=p_budget_min then 10
            when p_budget_min is not null or p_budget_max is not null then 5 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('budget',pts);

  pts:=case when coalesce(p_media_count,0)>0 then 5 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('attachment',pts);

  pts:=case when char_length(trim(coalesce(p_verification_note,'')))>=10 then 5 else 0 end;
  s:=s+pts; b:=b||jsonb_build_object('verification',pts);

  return query select s,b||jsonb_build_object('applies',true,'minimum_publish_score',60);
end $$;

create or replace function public.create_market_post_v5(
  p_kind text,p_category text,p_title text,p_description text,p_technical_requirements text,
  p_quantity numeric,p_unit text,p_city text,p_country text,p_delivery_date date,p_offer_deadline date,
  p_presentation_type text,p_commercial_model text,p_price numeric,p_currency text,
  p_budget_min numeric,p_budget_max numeric,
  p_minimum_order numeric,p_minimum_order_unit text,p_lead_time_days integer,
  p_target_markets text[],p_verification_note text,p_media_paths text[],p_media_types text[]
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  c uuid; v uuid; media_count integer; i integer;
  cover_path text; cover_type text; normalized_targets text[];
  qscore integer; qbreak jsonb;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'not authorized'; end if;

  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  normalized_targets:=coalesce(array(
    select distinct trim(x) from unnest(coalesce(p_target_markets,'{}'::text[])) x
    where trim(x)<>'' limit 20
  ),'{}'::text[]);

  if p_kind not in ('goods_demand','goods_supply','service_demand','service_supply')
    or p_category is null or char_length(trim(p_category)) not between 2 and 120
    or p_title is null or char_length(trim(p_title)) not between 3 and 220
    or p_description is null or char_length(trim(p_description)) not between 10 and 8000
    or char_length(coalesce(p_technical_requirements,''))>5000
    or (p_quantity is not null and p_quantity<=0)
    or char_length(coalesce(p_unit,''))>40
    or p_city is null or char_length(trim(p_city)) not between 2 and 100
    or p_country is null or char_length(trim(p_country)) not between 2 and 100
    or (p_offer_deadline is not null and p_offer_deadline<current_date)
    or p_presentation_type not in ('product','service','distributorship','investment','technology','property','logistics','procurement','other')
    or p_commercial_model not in ('quote','fixed_price','starting_from','negotiable','contact')
    or (p_price is not null and p_price<=0)
    or p_currency not in ('TRY','USD','EUR','GBP')
    or (p_budget_min is not null and p_budget_min<=0)
    or (p_budget_max is not null and p_budget_max<=0)
    or (p_budget_min is not null and p_budget_max is not null and p_budget_max<p_budget_min)
    or (p_minimum_order is not null and p_minimum_order<=0)
    or char_length(coalesce(p_minimum_order_unit,''))>40
    or (p_lead_time_days is not null and p_lead_time_days not between 0 and 3650)
    or exists(select 1 from unnest(normalized_targets) x where char_length(x)>100)
    or char_length(coalesce(p_verification_note,''))>1200
  then raise exception 'invalid market post'; end if;

  if p_commercial_model in ('fixed_price','starting_from') and p_price is null
  then raise exception 'price required for selected commercial model'; end if;

  media_count:=coalesce(cardinality(p_media_paths),0);
  if media_count<>coalesce(cardinality(p_media_types),0) or media_count>8 then
    raise exception 'invalid media set';
  end if;

  if media_count>0 then
    for i in 1..media_count loop
      if p_media_types[i] not in ('image','video','document')
        or p_media_paths[i] is null
        or split_part(p_media_paths[i],'/',1)<>auth.uid()::text
        or not exists(
          select 1 from storage.objects o
          where o.bucket_id='opportunity-media' and o.name=p_media_paths[i] and o.owner_id=auth.uid()::text
        )
      then raise exception 'invalid opportunity media'; end if;
    end loop;
    cover_path:=p_media_paths[1]; cover_type:=p_media_types[1];
  end if;

  select q.score,q.breakdown into qscore,qbreak
  from public.market_request_quality(
    p_kind,p_category,p_title,p_description,p_technical_requirements,p_quantity,p_unit,
    p_delivery_date,p_offer_deadline,p_budget_min,p_budget_max,p_lead_time_days,p_verification_note,media_count
  ) q;

  if p_kind in ('goods_demand','service_demand') and coalesce(qscore,0)<60 then
    raise exception 'Talep kalite puanı en az 60/100 olmalıdır. Teknik kapsam, miktar/termin, teslim, bütçe veya ek bilgilerini güçlendirin.';
  end if;

  insert into public.market_posts(
    operation_id,company_id,created_by,kind,category,title,description,technical_requirements,
    quantity,unit,city,country,delivery_date,offer_deadline,presentation_type,commercial_model,
    price,currency,budget_min,budget_max,minimum_order,minimum_order_unit,lead_time_days,target_markets,
    verification_note,cover_media_path,cover_media_type,quality_score,quality_breakdown
  ) values(
    gen_random_uuid(),c,auth.uid(),p_kind,trim(p_category),trim(p_title),trim(p_description),
    nullif(trim(coalesce(p_technical_requirements,'')),''),
    p_quantity,nullif(trim(coalesce(p_unit,'')),''),trim(p_city),trim(p_country),p_delivery_date,p_offer_deadline,
    p_presentation_type,p_commercial_model,p_price,p_currency,p_budget_min,p_budget_max,p_minimum_order,
    nullif(trim(coalesce(p_minimum_order_unit,'')),''),p_lead_time_days,normalized_targets,
    nullif(trim(coalesce(p_verification_note,'')),''),cover_path,cover_type,qscore,coalesce(qbreak,'{}'::jsonb)
  ) returning id into v;

  if media_count>0 then
    for i in 1..media_count loop
      insert into public.market_post_media(post_id,storage_path,media_type,sort_order)
      values(v,p_media_paths[i],p_media_types[i],i-1);
    end loop;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_post_created','market_post',v,
    jsonb_build_object('kind',p_kind,'presentation_type',p_presentation_type,'commercial_model',p_commercial_model,
      'media_count',media_count,'quality_score',qscore));

  return v;
end $$;

revoke execute on function public.market_request_quality(text,text,text,text,text,numeric,text,date,date,numeric,numeric,integer,text,integer) from public,anon;
grant execute on function public.market_request_quality(text,text,text,text,text,numeric,text,date,date,numeric,numeric,integer,text,integer) to authenticated;
revoke execute on function public.create_market_post_v5(text,text,text,text,text,numeric,text,text,text,date,date,text,text,numeric,text,numeric,numeric,numeric,text,integer,text[],text,text[],text[]) from public,anon;
grant execute on function public.create_market_post_v5(text,text,text,text,text,numeric,text,text,text,date,date,text,text,numeric,text,numeric,numeric,numeric,text,integer,text[],text,text[],text[]) to authenticated;

-- 2) Kategori bazlı doğrulama
create table if not exists public.company_category_verifications(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  category_key text not null,
  category_name text not null,
  status text not null default 'pending',
  source_mode text not null default 'manual',
  source_provider text not null,
  evidence_summary text,
  checked_at timestamptz not null default now(),
  expires_at timestamptz,
  created_by uuid not null references public.profiles(id),
  updated_at timestamptz not null default now(),
  unique(company_id,category_key),
  constraint company_category_verification_key_len check(char_length(category_key) between 2 and 120),
  constraint company_category_verification_name_len check(char_length(category_name) between 2 and 120),
  constraint company_category_verification_status check(status in ('pending','verified','failed','expired')),
  constraint company_category_verification_mode check(source_mode in ('internal','manual','api')),
  constraint company_category_verification_provider_len check(char_length(source_provider) between 2 and 100),
  constraint company_category_verification_evidence_len check(evidence_summary is null or char_length(evidence_summary)<=2000)
);
create index if not exists company_category_verification_company_idx
  on public.company_category_verifications(company_id,status,expires_at);
create index if not exists company_category_verification_category_idx
  on public.company_category_verifications(category_key,status,expires_at);

alter table public.company_category_verifications enable row level security;
drop policy if exists company_category_verifications_read on public.company_category_verifications;
create policy company_category_verifications_read on public.company_category_verifications
for select to authenticated using(
  public.is_active_user() and (
    public.is_admin()
    or public.is_company_member(company_id)
    or (status='verified' and (expires_at is null or expires_at>clock_timestamp()))
  )
);
revoke all on public.company_category_verifications from anon,authenticated;
grant select on public.company_category_verifications to authenticated;

create or replace function public.admin_upsert_category_verification(
  p_company uuid,p_category text,p_status text,p_source_mode text,p_source_provider text,
  p_evidence_summary text,p_expires_at timestamptz
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare v uuid; k text;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if not exists(select 1 from public.companies where id=p_company and is_active) then raise exception 'company not found'; end if;
  k:=lower(regexp_replace(trim(coalesce(p_category,'')),'\s+',' ','g'));
  if char_length(k) not between 2 and 120
    or p_status not in ('pending','verified','failed','expired')
    or p_source_mode not in ('internal','manual','api')
    or char_length(trim(coalesce(p_source_provider,''))) not between 2 and 100
    or char_length(coalesce(p_evidence_summary,''))>2000
  then raise exception 'invalid category verification'; end if;

  insert into public.company_category_verifications(
    company_id,category_key,category_name,status,source_mode,source_provider,evidence_summary,checked_at,expires_at,created_by
  ) values(
    p_company,k,trim(p_category),p_status,p_source_mode,trim(p_source_provider),
    nullif(trim(coalesce(p_evidence_summary,'')),''),clock_timestamp(),p_expires_at,auth.uid()
  )
  on conflict(company_id,category_key) do update set
    category_name=excluded.category_name,status=excluded.status,source_mode=excluded.source_mode,
    source_provider=excluded.source_provider,evidence_summary=excluded.evidence_summary,
    checked_at=clock_timestamp(),expires_at=excluded.expires_at,updated_at=clock_timestamp()
  returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'category_verification_updated','company',p_company,
    jsonb_build_object('verification_id',v,'category',trim(p_category),'status',p_status,'provider',trim(p_source_provider)));
  return v;
end $$;

create or replace function public.market_post_category_verification_snapshot(p_post uuid)
returns table(category_name text,status text,checked_at timestamptz,expires_at timestamptz,evidence_summary text)
language sql stable security definer set search_path=public
as $$
  select v.category_name,v.status,v.checked_at,v.expires_at,v.evidence_summary
  from public.market_posts p
  join public.company_category_verifications v
    on v.company_id=p.company_id
   and (
     v.category_key=lower(regexp_replace(trim(p.category),'\s+',' ','g'))
     or lower(p.category) like '%'||v.category_key||'%'
     or v.category_key like '%'||lower(p.category)||'%'
   )
  where p.id=p_post
    and p.status in ('active','matched','completed')
    and v.status='verified'
    and (v.expires_at is null or v.expires_at>clock_timestamp())
  order by v.checked_at desc
  limit 1
$$;

revoke execute on function public.admin_upsert_category_verification(uuid,text,text,text,text,text,timestamptz) from public,anon;
grant execute on function public.admin_upsert_category_verification(uuid,text,text,text,text,text,timestamptz) to authenticated;
revoke execute on function public.market_post_category_verification_snapshot(uuid) from public,anon;
grant execute on function public.market_post_category_verification_snapshot(uuid) to authenticated;

-- Verified category is a sourcing relevance signal (+15)
create or replace function public.sourcing_project_candidates(p_project uuid,p_limit integer default 50)
returns table(
  candidate_post_id uuid,kind text,category text,title text,description text,quantity numeric,unit text,
  city text,delivery_date date,offer_deadline date,published_at timestamptz,relevance_score integer
)
language plpgsql stable security definer set search_path=public
as $$
declare pr public.sourcing_projects;
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null or not public.is_company_member(pr.company_id) then raise exception 'not authorized'; end if;

  return query
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at,
    (
      case when pr.category is not null and lower(p.category)=lower(pr.category) then 40
           when pr.category is not null and lower(p.category) like '%'||lower(pr.category)||'%' then 25 else 0 end
      + case when pr.city is not null and lower(p.city)=lower(pr.city) then 20 else 0 end
      + case when pr.query_text is not null and lower(p.title) like '%'||lower(pr.query_text)||'%' then 30 else 0 end
      + case when pr.query_text is not null and lower(p.description) like '%'||lower(pr.query_text)||'%' then 10 else 0 end
      + case when exists(
          select 1 from public.company_category_verifications cv
          where cv.company_id=p.company_id and cv.status='verified'
            and (cv.expires_at is null or cv.expires_at>clock_timestamp())
            and (
              cv.category_key=lower(regexp_replace(trim(p.category),'\s+',' ','g'))
              or lower(p.category) like '%'||cv.category_key||'%'
              or cv.category_key like '%'||lower(p.category)||'%'
            )
        ) then 15 else 0 end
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

-- 3) Capability Passport 2.0
alter table public.company_capability_passports
  add column if not exists machines jsonb not null default '[]'::jsonb,
  add column if not exists processes text[] not null default '{}'::text[],
  add column if not exists tolerances text[] not null default '{}'::text[],
  add column if not exists capacity_value numeric(16,3),
  add column if not exists capacity_unit text,
  add column if not exists capacity_period text,
  add column if not exists shift_count integer,
  add column if not exists service_radius_km integer,
  add column if not exists minimum_order_note text;

alter table public.company_capability_passports drop constraint if exists capability_passport_machines_array;
alter table public.company_capability_passports add constraint capability_passport_machines_array
  check(jsonb_typeof(machines)='array' and jsonb_array_length(machines)<=40);
alter table public.company_capability_passports drop constraint if exists capability_passport_processes_count;
alter table public.company_capability_passports add constraint capability_passport_processes_count check(cardinality(processes)<=40);
alter table public.company_capability_passports drop constraint if exists capability_passport_tolerances_count;
alter table public.company_capability_passports add constraint capability_passport_tolerances_count check(cardinality(tolerances)<=30);
alter table public.company_capability_passports drop constraint if exists capability_passport_capacity_value;
alter table public.company_capability_passports add constraint capability_passport_capacity_value check(capacity_value is null or capacity_value>0);
alter table public.company_capability_passports drop constraint if exists capability_passport_capacity_unit_len;
alter table public.company_capability_passports add constraint capability_passport_capacity_unit_len check(capacity_unit is null or char_length(capacity_unit)<=60);
alter table public.company_capability_passports drop constraint if exists capability_passport_capacity_period;
alter table public.company_capability_passports add constraint capability_passport_capacity_period check(capacity_period is null or capacity_period in ('day','week','month','year'));
alter table public.company_capability_passports drop constraint if exists capability_passport_shift_count;
alter table public.company_capability_passports add constraint capability_passport_shift_count check(shift_count is null or shift_count between 1 and 4);
alter table public.company_capability_passports drop constraint if exists capability_passport_radius;
alter table public.company_capability_passports add constraint capability_passport_radius check(service_radius_km is null or service_radius_km between 1 and 20000);
alter table public.company_capability_passports drop constraint if exists capability_passport_min_order_note_len;
alter table public.company_capability_passports add constraint capability_passport_min_order_note_len check(minimum_order_note is null or char_length(minimum_order_note)<=1000);

create or replace function public.upsert_company_capability_passport_v2(
  p_summary text,p_capabilities text[],p_products_services text[],p_sectors text[],p_service_regions text[],
  p_languages text[],p_certifications text[],p_capacity_note text,p_export_ready boolean,p_open_to_sourcing boolean,
  p_machines jsonb,p_processes text[],p_tolerances text[],p_capacity_value numeric,p_capacity_unit text,
  p_capacity_period text,p_shift_count integer,p_service_radius_km integer,p_minimum_order_note text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  c uuid; caps text[]; prods text[]; secs text[]; regs text[]; langs text[]; certs text[];
  procs text[]; tols text[]; machine_item jsonb;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;

  caps:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_capabilities,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);
  prods:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_products_services,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);
  secs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_sectors,'{}'::text[])) x where trim(x)<>'' limit 20),'{}'::text[]);
  regs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_service_regions,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);
  langs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_languages,'{}'::text[])) x where trim(x)<>'' limit 15),'{}'::text[]);
  certs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_certifications,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);
  procs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_processes,'{}'::text[])) x where trim(x)<>'' limit 40),'{}'::text[]);
  tols:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_tolerances,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);

  if char_length(coalesce(p_summary,''))>2000 or char_length(coalesce(p_capacity_note,''))>2000
    or char_length(coalesce(p_minimum_order_note,''))>1000
    or exists(select 1 from unnest(caps||prods||secs||regs||langs||certs||procs||tols) x where char_length(x)>120)
    or jsonb_typeof(coalesce(p_machines,'[]'::jsonb))<>'array' or jsonb_array_length(coalesce(p_machines,'[]'::jsonb))>40
    or (p_capacity_value is not null and p_capacity_value<=0)
    or char_length(coalesce(p_capacity_unit,''))>60
    or (p_capacity_period is not null and p_capacity_period not in ('day','week','month','year'))
    or (p_shift_count is not null and p_shift_count not between 1 and 4)
    or (p_service_radius_km is not null and p_service_radius_km not between 1 and 20000)
  then raise exception 'invalid capability passport'; end if;

  for machine_item in select value from jsonb_array_elements(coalesce(p_machines,'[]'::jsonb))
  loop
    if jsonb_typeof(machine_item)<>'object'
      or char_length(trim(coalesce(machine_item->>'name',''))) not between 2 and 160
      or coalesce((machine_item->>'count')::integer,0) not between 1 and 9999
      or char_length(coalesce(machine_item->>'note',''))>500
    then raise exception 'invalid machine item'; end if;
  end loop;

  insert into public.company_capability_passports(
    company_id,summary,capabilities,products_services,sectors,service_regions,languages,certifications,capacity_note,
    export_ready,open_to_sourcing,machines,processes,tolerances,capacity_value,capacity_unit,capacity_period,
    shift_count,service_radius_km,minimum_order_note,created_by,updated_by
  ) values(
    c,nullif(trim(coalesce(p_summary,'')),''),caps,prods,secs,regs,langs,certs,nullif(trim(coalesce(p_capacity_note,'')),''),
    coalesce(p_export_ready,false),coalesce(p_open_to_sourcing,true),coalesce(p_machines,'[]'::jsonb),procs,tols,
    p_capacity_value,nullif(trim(coalesce(p_capacity_unit,'')),''),p_capacity_period,p_shift_count,p_service_radius_km,
    nullif(trim(coalesce(p_minimum_order_note,'')),''),auth.uid(),auth.uid()
  )
  on conflict(company_id) do update set
    summary=excluded.summary,capabilities=excluded.capabilities,products_services=excluded.products_services,
    sectors=excluded.sectors,service_regions=excluded.service_regions,languages=excluded.languages,
    certifications=excluded.certifications,capacity_note=excluded.capacity_note,export_ready=excluded.export_ready,
    open_to_sourcing=excluded.open_to_sourcing,machines=excluded.machines,processes=excluded.processes,
    tolerances=excluded.tolerances,capacity_value=excluded.capacity_value,capacity_unit=excluded.capacity_unit,
    capacity_period=excluded.capacity_period,shift_count=excluded.shift_count,service_radius_km=excluded.service_radius_km,
    minimum_order_note=excluded.minimum_order_note,updated_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'capability_passport_v2_updated','company',c,
    jsonb_build_object('machines',jsonb_array_length(coalesce(p_machines,'[]'::jsonb)),'processes',cardinality(procs),
      'tolerances',cardinality(tols),'open_to_sourcing',coalesce(p_open_to_sourcing,true)));
  return c;
end $$;

revoke execute on function public.upsert_company_capability_passport_v2(
  text,text[],text[],text[],text[],text[],text[],text,boolean,boolean,jsonb,text[],text[],numeric,text,text,integer,integer,text
) from public,anon;
grant execute on function public.upsert_company_capability_passport_v2(
  text,text[],text[],text[],text[],text[],text[],text,boolean,boolean,jsonb,text[],text[],numeric,text,text,integer,integer,text
) to authenticated;

-- 4) İşlem bazlı Uyuşmazlık / Garanti Merkezi
create table if not exists public.transaction_cases(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  opened_by uuid not null references public.profiles(id),
  opened_company_id uuid not null references public.companies(id),
  case_type text not null,
  requested_resolution text not null,
  description text not null,
  status text not null default 'open',
  admin_resolution text,
  resolved_by uuid references public.profiles(id),
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint transaction_case_type check(case_type in ('quality','delivery','quantity','payment','technical','warranty','other')),
  constraint transaction_case_resolution_len check(char_length(requested_resolution) between 2 and 1000),
  constraint transaction_case_description_len check(char_length(description) between 10 and 8000),
  constraint transaction_case_status check(status in ('open','waiting_counterparty','under_review','resolved','closed')),
  constraint transaction_case_admin_resolution_len check(admin_resolution is null or char_length(admin_resolution)<=8000)
);

create table if not exists public.transaction_case_events(
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.transaction_cases(id) on delete cascade,
  actor_id uuid not null references public.profiles(id),
  actor_company_id uuid references public.companies(id),
  event_type text not null,
  body text not null,
  created_at timestamptz not null default now(),
  constraint transaction_case_event_type check(event_type in ('opened','response','status','resolution')),
  constraint transaction_case_event_body_len check(char_length(body) between 1 and 8000)
);

create index if not exists transaction_cases_operation_idx on public.transaction_cases(operation_id,status,created_at desc);
create index if not exists transaction_cases_status_idx on public.transaction_cases(status,updated_at desc);
create index if not exists transaction_case_events_case_idx on public.transaction_case_events(case_id,created_at);

alter table public.transaction_cases enable row level security;
alter table public.transaction_case_events enable row level security;

drop policy if exists transaction_cases_read on public.transaction_cases;
create policy transaction_cases_read on public.transaction_cases
for select to authenticated using(
  public.is_active_user() and (
    public.is_admin() or exists(
      select 1 from public.transaction_rooms r
      where r.operation_id=transaction_cases.operation_id
        and (public.is_company_member(r.owner_company_id) or public.is_company_member(r.counterparty_company_id))
    )
  )
);

drop policy if exists transaction_case_events_read on public.transaction_case_events;
create policy transaction_case_events_read on public.transaction_case_events
for select to authenticated using(
  public.is_active_user() and (
    public.is_admin() or exists(
      select 1 from public.transaction_cases c
      join public.transaction_rooms r on r.operation_id=c.operation_id
      where c.id=transaction_case_events.case_id
        and (public.is_company_member(r.owner_company_id) or public.is_company_member(r.counterparty_company_id))
    )
  )
);

revoke all on public.transaction_cases,public.transaction_case_events from anon,authenticated;
grant select on public.transaction_cases,public.transaction_case_events to authenticated;

create or replace function public.open_transaction_case(
  p_operation uuid,p_case_type text,p_requested_resolution text,p_description text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; r public.transaction_rooms; v uuid;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null or c not in (r.owner_company_id,r.counterparty_company_id) then raise exception 'not authorized'; end if;
  if r.status='cancelled' then raise exception 'cancelled transaction'; end if;
  if p_case_type not in ('quality','delivery','quantity','payment','technical','warranty','other')
    or char_length(trim(coalesce(p_requested_resolution,''))) not between 2 and 1000
    or char_length(trim(coalesce(p_description,''))) not between 10 and 8000
  then raise exception 'invalid case'; end if;

  insert into public.transaction_cases(operation_id,opened_by,opened_company_id,case_type,requested_resolution,description,status)
  values(p_operation,auth.uid(),c,p_case_type,trim(p_requested_resolution),trim(p_description),'open')
  returning id into v;

  insert into public.transaction_case_events(case_id,actor_id,actor_company_id,event_type,body)
  values(v,auth.uid(),c,'opened',trim(p_description));

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_case_opened','transaction_case',v,
    jsonb_build_object('operation_id',p_operation,'case_type',p_case_type));
  return v;
end $$;

create or replace function public.respond_transaction_case(p_case uuid,p_body text)
returns void
language plpgsql security definer set search_path=public
as $$
declare c uuid; tc public.transaction_cases; r public.transaction_rooms;
begin
  c:=public.current_company_id();
  select * into tc from public.transaction_cases where id=p_case;
  if tc.id is null then raise exception 'case not found'; end if;
  select * into r from public.transaction_rooms where operation_id=tc.operation_id;
  if c is null or c not in (r.owner_company_id,r.counterparty_company_id) then raise exception 'not authorized'; end if;
  if tc.status in ('resolved','closed') then raise exception 'case closed'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 8000 then raise exception 'invalid response'; end if;

  insert into public.transaction_case_events(case_id,actor_id,actor_company_id,event_type,body)
  values(p_case,auth.uid(),c,'response',trim(p_body));
  update public.transaction_cases set
    status=case when c=opened_company_id then 'waiting_counterparty' else 'under_review' end,
    updated_at=clock_timestamp()
  where id=p_case;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_case_response','transaction_case',p_case,jsonb_build_object('operation_id',tc.operation_id));
end $$;

create or replace function public.admin_resolve_transaction_case(p_case uuid,p_status text,p_resolution text)
returns void
language plpgsql security definer set search_path=public
as $$
declare tc public.transaction_cases;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_status not in ('under_review','resolved','closed')
    or char_length(trim(coalesce(p_resolution,''))) not between 2 and 8000
  then raise exception 'invalid resolution'; end if;
  select * into tc from public.transaction_cases where id=p_case for update;
  if tc.id is null then raise exception 'case not found'; end if;

  update public.transaction_cases set status=p_status,admin_resolution=trim(p_resolution),
    resolved_by=case when p_status in ('resolved','closed') then auth.uid() else resolved_by end,
    resolved_at=case when p_status in ('resolved','closed') then clock_timestamp() else resolved_at end,
    updated_at=clock_timestamp()
  where id=p_case;

  insert into public.transaction_case_events(case_id,actor_id,actor_company_id,event_type,body)
  values(p_case,auth.uid(),null,case when p_status in ('resolved','closed') then 'resolution' else 'status' end,trim(p_resolution));

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_case_admin_update','transaction_case',p_case,
    jsonb_build_object('operation_id',tc.operation_id,'status',p_status));
end $$;

revoke execute on function public.open_transaction_case(uuid,text,text,text),
  public.respond_transaction_case(uuid,text),
  public.admin_resolve_transaction_case(uuid,text,text) from public,anon;
grant execute on function public.open_transaction_case(uuid,text,text,text),
  public.respond_transaction_case(uuid,text),
  public.admin_resolve_transaction_case(uuid,text,text) to authenticated;



-- Public-to-authenticated opportunity snapshot for Capability Passport 2.0
create or replace function public.market_post_capability_snapshot_v2(p_post uuid)
returns table(
  summary text,capabilities text[],products_services text[],sectors text[],service_regions text[],
  languages text[],certifications text[],capacity_note text,export_ready boolean,
  machines jsonb,processes text[],tolerances text[],capacity_value numeric,capacity_unit text,
  capacity_period text,shift_count integer,service_radius_km integer,minimum_order_note text,
  provider_verified boolean,approved_documents integer,completed_operations integer,platform_score numeric
)
language plpgsql stable security definer set search_path=public
as $$
declare c uuid;
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  select company_id into c from public.market_posts where id=p_post and status in ('active','matched','completed');
  if c is null then raise exception 'post not available'; end if;

  return query
  select
    p.summary,coalesce(p.capabilities,'{}'::text[]),coalesce(p.products_services,'{}'::text[]),
    coalesce(p.sectors,'{}'::text[]),coalesce(p.service_regions,'{}'::text[]),
    coalesce(p.languages,'{}'::text[]),coalesce(p.certifications,'{}'::text[]),
    p.capacity_note,coalesce(p.export_ready,false),
    coalesce(p.machines,'[]'::jsonb),coalesce(p.processes,'{}'::text[]),coalesce(p.tolerances,'{}'::text[]),
    p.capacity_value,p.capacity_unit,p.capacity_period,p.shift_count,p.service_radius_km,p.minimum_order_note,
    coalesce(sp.verification_status='verified',false),
    coalesce((
      select count(*)::integer from public.provider_documents d
      where d.provider_id=sp.id and d.status='approved' and (d.expires_on is null or d.expires_on>=current_date)
    ),0),
    coalesce((
      select count(*)::integer from public.transaction_rooms tr
      where tr.status='completed' and (tr.owner_company_id=c or tr.counterparty_company_id=c)
    ),0),
    sp.platform_score
  from public.companies co
  left join public.company_capability_passports p on p.company_id=co.id
  left join public.service_providers sp on sp.company_id=co.id
  where co.id=c and co.is_active
  limit 1;
end $$;

revoke execute on function public.market_post_capability_snapshot_v2(uuid) from public,anon;
grant execute on function public.market_post_capability_snapshot_v2(uuid) to authenticated;

commit;
