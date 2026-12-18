
begin;

create table if not exists public.company_capability_passports(
  company_id uuid primary key references public.companies(id) on delete cascade,
  summary text,
  capabilities text[] not null default '{}'::text[],
  products_services text[] not null default '{}'::text[],
  sectors text[] not null default '{}'::text[],
  service_regions text[] not null default '{}'::text[],
  languages text[] not null default '{}'::text[],
  certifications text[] not null default '{}'::text[],
  capacity_note text,
  export_ready boolean not null default false,
  open_to_sourcing boolean not null default true,
  created_by uuid not null references public.profiles(id),
  updated_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint capability_passport_summary_len check(summary is null or char_length(summary)<=2000),
  constraint capability_passport_capacity_len check(capacity_note is null or char_length(capacity_note)<=2000),
  constraint capability_passport_capabilities_count check(cardinality(capabilities)<=30),
  constraint capability_passport_products_count check(cardinality(products_services)<=30),
  constraint capability_passport_sectors_count check(cardinality(sectors)<=20),
  constraint capability_passport_regions_count check(cardinality(service_regions)<=30),
  constraint capability_passport_languages_count check(cardinality(languages)<=15),
  constraint capability_passport_certifications_count check(cardinality(certifications)<=30)
);

create index if not exists capability_passports_open_idx
on public.company_capability_passports(open_to_sourcing,updated_at desc);

alter table public.company_capability_passports enable row level security;

create or replace function public.can_view_company_capability(p_company uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.is_active_user() and (
    public.is_admin()
    or public.is_company_member(p_company)
    or exists(
      select 1 from public.transaction_rooms r
      where (r.owner_company_id=public.current_company_id() and r.counterparty_company_id=p_company)
         or (r.counterparty_company_id=public.current_company_id() and r.owner_company_id=p_company)
    )
  )
$$;

drop policy if exists company_capability_passports_read on public.company_capability_passports;
create policy company_capability_passports_read on public.company_capability_passports
for select to authenticated using(public.can_view_company_capability(company_id));

revoke all on public.company_capability_passports from anon,authenticated;
grant select on public.company_capability_passports to authenticated;

create or replace function public.upsert_company_capability_passport(
  p_summary text,
  p_capabilities text[],
  p_products_services text[],
  p_sectors text[],
  p_service_regions text[],
  p_languages text[],
  p_certifications text[],
  p_capacity_note text,
  p_export_ready boolean,
  p_open_to_sourcing boolean
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  caps text[];
  prods text[];
  secs text[];
  regs text[];
  langs text[];
  certs text[];
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;

  caps:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_capabilities,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);
  prods:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_products_services,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);
  secs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_sectors,'{}'::text[])) x where trim(x)<>'' limit 20),'{}'::text[]);
  regs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_service_regions,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);
  langs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_languages,'{}'::text[])) x where trim(x)<>'' limit 15),'{}'::text[]);
  certs:=coalesce(array(select distinct trim(x) from unnest(coalesce(p_certifications,'{}'::text[])) x where trim(x)<>'' limit 30),'{}'::text[]);

  if char_length(coalesce(p_summary,''))>2000
     or char_length(coalesce(p_capacity_note,''))>2000
     or exists(select 1 from unnest(caps||prods||secs||regs||langs||certs) x where char_length(x)>120)
  then raise exception 'invalid capability passport'; end if;

  insert into public.company_capability_passports(
    company_id,summary,capabilities,products_services,sectors,service_regions,languages,certifications,
    capacity_note,export_ready,open_to_sourcing,created_by,updated_by
  ) values(
    c,nullif(trim(coalesce(p_summary,'')),''),caps,prods,secs,regs,langs,certs,
    nullif(trim(coalesce(p_capacity_note,'')),''),coalesce(p_export_ready,false),coalesce(p_open_to_sourcing,true),auth.uid(),auth.uid()
  )
  on conflict(company_id) do update set
    summary=excluded.summary,
    capabilities=excluded.capabilities,
    products_services=excluded.products_services,
    sectors=excluded.sectors,
    service_regions=excluded.service_regions,
    languages=excluded.languages,
    certifications=excluded.certifications,
    capacity_note=excluded.capacity_note,
    export_ready=excluded.export_ready,
    open_to_sourcing=excluded.open_to_sourcing,
    updated_by=auth.uid(),
    updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'capability_passport_updated','company',c,
    jsonb_build_object('capabilities',cardinality(caps),'products_services',cardinality(prods),'open_to_sourcing',coalesce(p_open_to_sourcing,true)));

  return c;
end $$;

create or replace function public.company_capability_snapshot(p_company uuid)
returns table(
  company_id uuid,
  company_name text,
  city text,
  sector text,
  summary text,
  capabilities text[],
  products_services text[],
  sectors text[],
  service_regions text[],
  languages text[],
  certifications text[],
  capacity_note text,
  export_ready boolean,
  open_to_sourcing boolean,
  provider_verified boolean,
  approved_documents integer,
  completed_operations integer,
  platform_score numeric,
  updated_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not public.can_view_company_capability(p_company) then raise exception 'not authorized'; end if;

  return query
  select
    c.id,c.name,c.city,c.sector,
    p.summary,coalesce(p.capabilities,'{}'::text[]),coalesce(p.products_services,'{}'::text[]),
    coalesce(p.sectors,'{}'::text[]),coalesce(p.service_regions,'{}'::text[]),
    coalesce(p.languages,'{}'::text[]),coalesce(p.certifications,'{}'::text[]),
    p.capacity_note,coalesce(p.export_ready,false),coalesce(p.open_to_sourcing,true),
    coalesce(sp.verification_status='verified',false),
    coalesce((
      select count(*)::integer from public.provider_documents d
      where d.provider_id=sp.id and d.status='approved' and (d.expires_on is null or d.expires_on>=current_date)
    ),0),
    coalesce((
      select count(*)::integer
      from public.transaction_rooms tr
      where tr.status='completed' and (tr.owner_company_id=c.id or tr.counterparty_company_id=c.id)
    ),0),
    sp.platform_score,
    p.updated_at
  from public.companies c
  left join public.company_capability_passports p on p.company_id=c.id
  left join public.service_providers sp on sp.company_id=c.id
  where c.id=p_company and c.is_active
  limit 1;
end $$;

create or replace function public.market_post_capability_snapshot(p_post uuid)
returns table(
  summary text,
  capabilities text[],
  products_services text[],
  sectors text[],
  service_regions text[],
  languages text[],
  certifications text[],
  capacity_note text,
  export_ready boolean,
  provider_verified boolean,
  approved_documents integer,
  completed_operations integer,
  platform_score numeric
)
language plpgsql stable security definer
set search_path=public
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

revoke execute on function public.upsert_company_capability_passport(text,text[],text[],text[],text[],text[],text[],text,boolean,boolean),
  public.company_capability_snapshot(uuid),public.market_post_capability_snapshot(uuid)
from public,anon;

grant execute on function public.upsert_company_capability_passport(text,text[],text[],text[],text[],text[],text[],text,boolean,boolean),
  public.company_capability_snapshot(uuid),public.market_post_capability_snapshot(uuid)
to authenticated;

commit;
