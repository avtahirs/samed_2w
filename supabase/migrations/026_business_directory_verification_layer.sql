
begin;

create table if not exists public.business_sectors(
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  description text not null,
  sort_order integer not null default 100,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint business_sector_slug check(slug ~ '^[a-z0-9-]+$'),
  constraint business_sector_name_len check(char_length(name) between 2 and 120),
  constraint business_sector_description_len check(char_length(description) between 10 and 1200)
);

create table if not exists public.business_categories(
  id uuid primary key default gen_random_uuid(),
  sector_id uuid not null references public.business_sectors(id) on delete cascade,
  slug text not null,
  name text not null,
  description text not null,
  keywords text[] not null default '{}'::text[],
  sort_order integer not null default 100,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(sector_id,slug),
  constraint business_category_slug check(slug ~ '^[a-z0-9-]+$'),
  constraint business_category_name_len check(char_length(name) between 2 and 140),
  constraint business_category_description_len check(char_length(description) between 10 and 1200),
  constraint business_category_keywords_count check(cardinality(keywords)<=30)
);

create table if not exists public.business_products(
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.business_categories(id) on delete cascade,
  slug text not null unique,
  name text not null,
  description text not null,
  keywords text[] not null default '{}'::text[],
  sort_order integer not null default 100,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint business_product_slug check(slug ~ '^[a-z0-9-]+$'),
  constraint business_product_name_len check(char_length(name) between 2 and 160),
  constraint business_product_description_len check(char_length(description) between 10 and 1600),
  constraint business_product_keywords_count check(cardinality(keywords)<=30)
);

alter table public.business_sectors enable row level security;
alter table public.business_categories enable row level security;
alter table public.business_products enable row level security;

drop policy if exists business_sectors_public_read on public.business_sectors;
create policy business_sectors_public_read on public.business_sectors
for select to anon,authenticated using(is_active);

drop policy if exists business_categories_public_read on public.business_categories;
create policy business_categories_public_read on public.business_categories
for select to anon,authenticated using(is_active);

drop policy if exists business_products_public_read on public.business_products;
create policy business_products_public_read on public.business_products
for select to anon,authenticated using(is_active);

revoke all on public.business_sectors,public.business_categories,public.business_products from anon,authenticated;
grant select on public.business_sectors,public.business_categories,public.business_products to anon,authenticated;

insert into public.business_sectors(slug,name,description,sort_order)
values
('makine-endustriyel-ekipman','Makine ve Endüstriyel Ekipman','Makine imalatı, talaşlı imalat, endüstriyel ekipman, yedek parça ve üretim kabiliyetlerini talep ve sunumlarla buluşturan seçilmiş WEONDU dikeyi.',10),
('endustriyel-ambalaj','Endüstriyel Ambalaj','Üretim, depolama ve lojistik operasyonlarında kullanılan endüstriyel ambalaj, palet, kasa ve taşıma çözümlerine odaklanan seçilmiş WEONDU dikeyi.',20)
on conflict(slug) do update set name=excluded.name,description=excluded.description,sort_order=excluded.sort_order,is_active=true;

insert into public.business_categories(sector_id,slug,name,description,keywords,sort_order)
select s.id,v.slug,v.name,v.description,v.keywords,v.sort_order
from public.business_sectors s
join (values
('makine-endustriyel-ekipman','cnc-talasli-imalat','CNC ve Talaşlı İmalat','CNC torna, freze, işleme merkezi ve hassas talaşlı imalat talepleri ile üretim kapasitesi sunumları.',array['cnc','talaşlı imalat','talaşlı','torna','freze','işleme merkezi','hassas işleme']::text[],10),
('makine-endustriyel-ekipman','makine-yedek-parca','Makine ve Yedek Parça','Endüstriyel makine, özel makine, üretim ekipmanı ve makine yedek parça ihtiyaçları.',array['makine','yedek parça','endüstriyel ekipman','özel makine','üretim ekipmanı']::text[],20),
('makine-endustriyel-ekipman','endustriyel-otomasyon','Endüstriyel Otomasyon','PLC, HMI, servo, inverter ve üretim otomasyonu mal ve hizmet ihtiyaçları.',array['plc','hmi','servo','inverter','vfd','otomasyon','endüstriyel elektronik']::text[],30),
('endustriyel-ambalaj','palet-kasa','Palet ve Endüstriyel Kasa','Plastik, ahşap veya özel amaçlı palet ve endüstriyel taşıma kasaları.',array['palet','plastik palet','ahşap palet','kasa','endüstriyel kasa','taşıma kasası']::text[],10),
('endustriyel-ambalaj','koruyucu-ambalaj','Koruyucu Endüstriyel Ambalaj','Ürün ve ekipman sevkiyatında koruma sağlayan endüstriyel ambalaj ve paketleme çözümleri.',array['endüstriyel ambalaj','ambalaj','koruyucu ambalaj','paketleme','paketleme çözümü']::text[],20)
) as v(sector_slug,slug,name,description,keywords,sort_order)
on s.slug=v.sector_slug
on conflict(sector_id,slug) do update set
name=excluded.name,description=excluded.description,keywords=excluded.keywords,sort_order=excluded.sort_order,is_active=true;

insert into public.business_products(category_id,slug,name,description,keywords,sort_order)
select c.id,v.slug,v.name,v.description,v.keywords,v.sort_order
from public.business_categories c
join public.business_sectors s on s.id=c.sector_id
join (values
('makine-endustriyel-ekipman','cnc-talasli-imalat','cnc-parca-imalati','CNC Parça İmalatı','Teknik resme veya numuneye göre CNC torna, freze ve işleme merkezi ile parça imalatı.',array['cnc parça','cnc imalat','cnc torna','cnc freze','işlenmiş parça']::text[],10),
('makine-endustriyel-ekipman','makine-yedek-parca','makine-yedek-parca','Makine Yedek Parça','Üretim tesisleri ve endüstriyel makineler için yedek parça tedariki ve özel imalat.',array['makine yedek parça','yedek parça','özel parça','makine parçası']::text[],10),
('makine-endustriyel-ekipman','endustriyel-otomasyon','plc-servo-inverter','PLC, Servo ve Inverter','PLC, servo sürücü, inverter/VFD ve ilgili otomasyon bileşenleri için tedarik ve hizmet fırsatları.',array['plc','servo','servo drive','inverter','vfd','otomasyon bileşeni']::text[],10),
('endustriyel-ambalaj','palet-kasa','plastik-palet','Plastik Palet','Gıda, üretim, depo ve lojistik operasyonları için plastik palet talep ve sunumları.',array['plastik palet','palet']::text[],10),
('endustriyel-ambalaj','palet-kasa','endustriyel-kasa','Endüstriyel Kasa','Tekrar kullanılabilir taşıma kasası, plastik kasa ve endüstriyel lojistik kutusu çözümleri.',array['endüstriyel kasa','plastik kasa','taşıma kasası','lojistik kutusu']::text[],20),
('endustriyel-ambalaj','koruyucu-ambalaj','koruyucu-ambalaj-cozumu','Koruyucu Ambalaj Çözümü','Makine, parça ve sanayi ürünleri için koruyucu paketleme ve sevkiyat ambalajı çözümleri.',array['koruyucu ambalaj','endüstriyel ambalaj','sevkiyat ambalajı','paketleme']::text[],10)
) as v(sector_slug,category_slug,slug,name,description,keywords,sort_order)
on s.slug=v.sector_slug and c.slug=v.category_slug
on conflict(slug) do update set
name=excluded.name,description=excluded.description,keywords=excluded.keywords,sort_order=excluded.sort_order,is_active=true;

create table if not exists public.company_verification_records(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  check_type text not null,
  status text not null,
  source_mode text not null,
  source_provider text not null,
  source_reference text,
  checked_at timestamptz not null default now(),
  expires_at timestamptz,
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid not null references public.profiles(id),
  updated_at timestamptz not null default now(),
  unique(company_id,check_type,source_provider),
  constraint company_verification_type check(check_type in ('trade_registry','tax_registration','domain','contact','service_provider','document')),
  constraint company_verification_status check(status in ('pending','verified','failed','expired')),
  constraint company_verification_mode check(source_mode in ('internal','manual','api')),
  constraint company_verification_provider_len check(char_length(source_provider) between 2 and 100),
  constraint company_verification_reference_len check(source_reference is null or char_length(source_reference)<=300)
);

create index if not exists company_verification_company_idx
on public.company_verification_records(company_id,status,check_type);

alter table public.company_verification_records enable row level security;

drop policy if exists company_verification_admin_read on public.company_verification_records;
create policy company_verification_admin_read on public.company_verification_records
for select to authenticated using(public.is_admin());

revoke all on public.company_verification_records from anon,authenticated;
grant select on public.company_verification_records to authenticated;

create or replace function public.admin_upsert_company_verification(
  p_company uuid,p_check_type text,p_status text,p_source_mode text,p_source_provider text,
  p_source_reference text,p_expires_at timestamptz,p_metadata jsonb
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare v uuid;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if not exists(select 1 from public.companies where id=p_company and is_active) then raise exception 'company not found'; end if;
  if p_check_type not in ('trade_registry','tax_registration','domain','contact','service_provider','document')
     or p_status not in ('pending','verified','failed','expired')
     or p_source_mode not in ('internal','manual','api')
     or p_source_provider is null or char_length(trim(p_source_provider)) not between 2 and 100
     or char_length(coalesce(p_source_reference,''))>300
  then raise exception 'invalid verification record'; end if;

  insert into public.company_verification_records(
    company_id,check_type,status,source_mode,source_provider,source_reference,checked_at,expires_at,metadata,created_by
  ) values(
    p_company,p_check_type,p_status,p_source_mode,trim(p_source_provider),
    nullif(trim(coalesce(p_source_reference,'')),''),clock_timestamp(),p_expires_at,coalesce(p_metadata,'{}'::jsonb),auth.uid()
  )
  on conflict(company_id,check_type,source_provider) do update set
    status=excluded.status,source_mode=excluded.source_mode,source_reference=excluded.source_reference,
    checked_at=clock_timestamp(),expires_at=excluded.expires_at,metadata=excluded.metadata,updated_at=clock_timestamp()
  returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_verification_updated','company',p_company,
    jsonb_build_object('verification_id',v,'check_type',p_check_type,'status',p_status,'source_mode',p_source_mode,'provider',p_source_provider));
  return v;
end $$;

create or replace function public.market_post_verification_snapshot(p_post uuid)
returns table(
  trade_registry_verified boolean,
  tax_registration_verified boolean,
  domain_verified boolean,
  contact_verified boolean,
  provider_verified boolean,
  approved_documents integer,
  external_verified_checks integer,
  latest_check_at timestamptz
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
    exists(select 1 from public.company_verification_records v where v.company_id=c and v.check_type='trade_registry' and v.status='verified' and (v.expires_at is null or v.expires_at>clock_timestamp())),
    exists(select 1 from public.company_verification_records v where v.company_id=c and v.check_type='tax_registration' and v.status='verified' and (v.expires_at is null or v.expires_at>clock_timestamp())),
    exists(select 1 from public.company_verification_records v where v.company_id=c and v.check_type='domain' and v.status='verified' and (v.expires_at is null or v.expires_at>clock_timestamp())),
    exists(select 1 from public.company_verification_records v where v.company_id=c and v.check_type='contact' and v.status='verified' and (v.expires_at is null or v.expires_at>clock_timestamp())),
    exists(select 1 from public.service_providers sp where sp.company_id=c and sp.verification_status='verified'),
    coalesce((
      select count(*)::integer from public.provider_documents d
      join public.service_providers sp on sp.id=d.provider_id
      where sp.company_id=c and d.status='approved' and (d.expires_on is null or d.expires_on>=current_date)
    ),0),
    coalesce((
      select count(*)::integer from public.company_verification_records v
      where v.company_id=c and v.source_mode='api' and v.status='verified' and (v.expires_at is null or v.expires_at>clock_timestamp())
    ),0),
    (select max(v.checked_at) from public.company_verification_records v where v.company_id=c);
end $$;

create or replace function public.directory_market_feed(
  p_level text,p_slug text,p_limit integer default 50
) returns table(
  id uuid,kind text,category text,title text,description text,quantity numeric,unit text,city text,
  delivery_date date,offer_deadline date,published_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
declare keys text[];
begin
  if p_level='sector' then
    select array_agg(distinct lower(k)) into keys
    from public.business_sectors s
    join public.business_categories c on c.sector_id=s.id and c.is_active
    left join public.business_products p on p.category_id=c.id and p.is_active
    cross join lateral unnest(
      array[s.name,c.name]||coalesce(c.keywords,'{}'::text[])||
      case when p.id is null then '{}'::text[] else array[p.name]||coalesce(p.keywords,'{}'::text[]) end
    ) k
    where s.slug=p_slug and s.is_active;
  elsif p_level='category' then
    select array_agg(distinct lower(k)) into keys
    from public.business_categories c
    left join public.business_products p on p.category_id=c.id and p.is_active
    cross join lateral unnest(
      array[c.name]||coalesce(c.keywords,'{}'::text[])||
      case when p.id is null then '{}'::text[] else array[p.name]||coalesce(p.keywords,'{}'::text[]) end
    ) k
    where c.slug=p_slug and c.is_active;
  elsif p_level='product' then
    select array_agg(distinct lower(k)) into keys
    from public.business_products p
    cross join lateral unnest(array[p.name]||coalesce(p.keywords,'{}'::text[])) k
    where p.slug=p_slug and p.is_active;
  else
    raise exception 'invalid directory level';
  end if;

  if keys is null then return; end if;

  return query
  select m.id,m.kind,m.category,m.title,m.description,m.quantity,m.unit,m.city,m.delivery_date,m.offer_deadline,m.published_at
  from public.market_posts m
  where m.status='active'
    and exists(
      select 1 from unnest(keys) k
      where lower(m.category) like '%'||k||'%'
         or lower(m.title) like '%'||k||'%'
         or lower(m.description) like '%'||k||'%'
    )
  order by m.published_at desc
  limit least(greatest(coalesce(p_limit,50),1),100);
end $$;

create or replace function public.directory_capability_count(p_level text,p_slug text)
returns integer
language plpgsql stable security definer
set search_path=public
as $$
declare keys text[]; result_count integer;
begin
  if p_level='sector' then
    select array_agg(distinct lower(k)) into keys
    from public.business_sectors s
    join public.business_categories c on c.sector_id=s.id and c.is_active
    left join public.business_products p on p.category_id=c.id and p.is_active
    cross join lateral unnest(array[s.name,c.name]||coalesce(c.keywords,'{}'::text[])||case when p.id is null then '{}'::text[] else array[p.name]||coalesce(p.keywords,'{}'::text[]) end) k
    where s.slug=p_slug and s.is_active;
  elsif p_level='category' then
    select array_agg(distinct lower(k)) into keys
    from public.business_categories c
    left join public.business_products p on p.category_id=c.id and p.is_active
    cross join lateral unnest(array[c.name]||coalesce(c.keywords,'{}'::text[])||case when p.id is null then '{}'::text[] else array[p.name]||coalesce(p.keywords,'{}'::text[]) end) k
    where c.slug=p_slug and c.is_active;
  elsif p_level='product' then
    select array_agg(distinct lower(k)) into keys
    from public.business_products p
    cross join lateral unnest(array[p.name]||coalesce(p.keywords,'{}'::text[])) k
    where p.slug=p_slug and p.is_active;
  else
    raise exception 'invalid directory level';
  end if;

  if keys is null then return 0; end if;

  select count(*)::integer into result_count
  from public.company_capability_passports cp
  where cp.open_to_sourcing
    and exists(
      select 1
      from unnest(coalesce(cp.capabilities,'{}'::text[])||coalesce(cp.products_services,'{}'::text[])||coalesce(cp.sectors,'{}'::text[])) x,
           unnest(keys) k
      where lower(x) like '%'||k||'%' or k like '%'||lower(x)||'%'
    );
  return coalesce(result_count,0);
end $$;

revoke execute on function public.admin_upsert_company_verification(uuid,text,text,text,text,text,timestamptz,jsonb) from public,anon;
grant execute on function public.admin_upsert_company_verification(uuid,text,text,text,text,text,timestamptz,jsonb) to authenticated;

revoke execute on function public.market_post_verification_snapshot(uuid) from public,anon;
grant execute on function public.market_post_verification_snapshot(uuid) to authenticated;

revoke execute on function public.directory_market_feed(text,text,integer),public.directory_capability_count(text,text) from public;
grant execute on function public.directory_market_feed(text,text,integer),public.directory_capability_count(text,text) to anon,authenticated;

commit;
