-- WEONDU Faz 1 — SmartTag Lite
-- Deterministic, explainable tags derived from structured opportunity data.
begin;

alter table public.market_posts
  add column if not exists manual_smart_tags text[] not null default '{}'::text[],
  add column if not exists smart_tags text[] not null default '{}'::text[];

alter table public.market_posts drop constraint if exists market_manual_smart_tags_count;
alter table public.market_posts add constraint market_manual_smart_tags_count
  check(cardinality(manual_smart_tags)<=8);

alter table public.market_posts drop constraint if exists market_smart_tags_count;
alter table public.market_posts add constraint market_smart_tags_count
  check(cardinality(smart_tags)<=24);

create index if not exists market_posts_smart_tags_gin_idx
  on public.market_posts using gin(smart_tags);

create or replace function public.smarttag_clean(p_value text)
returns text
language sql immutable
set search_path=public
as $$
  select nullif(
    trim(regexp_replace(regexp_replace(coalesce(p_value,''),'[#|;,]+',' ','g'),'\s+',' ','g')),
    ''
  )
$$;

create or replace function public.derive_market_post_smart_tags()
returns trigger
language plpgsql
set search_path=public
as $$
declare
  tags text[];
begin
  if cardinality(coalesce(new.manual_smart_tags,'{}'::text[]))>8 then
    raise exception 'SmartTag Lite en fazla 8 kullanıcı etiketi kabul eder';
  end if;

  new.manual_smart_tags:=coalesce(array(
    select label
    from (
      select distinct on (lower(public.smarttag_clean(x)))
        public.smarttag_clean(x) as label,
        ord
      from unnest(coalesce(new.manual_smart_tags,'{}'::text[])) with ordinality as u(x,ord)
      where public.smarttag_clean(x) is not null
        and char_length(public.smarttag_clean(x)) between 2 and 60
      order by lower(public.smarttag_clean(x)),ord
    ) d
    order by ord
    limit 8
  ),'{}'::text[]);

  select coalesce(array_agg(label order by priority,ord,label),'{}'::text[]) into tags
  from (
    select distinct on (lower(label)) label,priority,ord
    from (
      select case new.kind
        when 'goods_demand' then 'Ürün Talebi'
        when 'goods_supply' then 'Ürün Sunumu'
        when 'service_demand' then 'Hizmet Talebi'
        when 'service_supply' then 'Hizmet Sunumu'
      end as label,10 as priority,1::bigint as ord

      union all select case new.presentation_type
        when 'product' then 'Ürün'
        when 'service' then 'Hizmet'
        when 'distributorship' then 'Bayilik / Distribütörlük'
        when 'investment' then 'Yatırım'
        when 'technology' then 'Teknoloji / Patent'
        when 'property' then 'Gayrimenkul'
        when 'logistics' then 'Lojistik'
        when 'procurement' then 'Satın Alma'
        else null end,12,2

      union all select public.smarttag_clean(new.category),15,3
      union all select case when new.hs_code is not null then 'HS '||left(new.hs_code,4) end,18,4
      union all select case when new.hs_code is not null and char_length(new.hs_code)>=6 then 'HS '||left(new.hs_code,6) end,18,5
      union all select case when new.hs_code is not null then 'GTİP '||new.hs_code end,18,6
      union all select public.smarttag_clean(new.country),25,7
      union all select public.smarttag_clean(new.city),26,8
      union all select case when new.origin_country is not null then 'Menşe: '||public.smarttag_clean(new.origin_country) end,27,9

      union all select case new.commercial_model
        when 'quote' then 'Teklif Al'
        when 'fixed_price' then 'Sabit Fiyat'
        when 'starting_from' then 'Başlangıç Fiyatı'
        when 'negotiable' then 'Pazarlığa Açık'
        when 'contact' then 'Görüşerek'
      end,30,10

      union all select case
        when new.lead_time_days is not null and new.lead_time_days<=7 then 'Hızlı Termin'
        when new.lead_time_days is not null and new.lead_time_days<=30 then '30 Gün İçinde'
        else null end,32,11

      union all select case when nullif(trim(coalesce(new.verification_note,'')),'') is not null then 'Belge / Doğrulama' end,34,12

      union all
      select public.smarttag_clean(x),40,100+ord
      from unnest(coalesce(new.target_markets,'{}'::text[])) with ordinality as u(x,ord)
      where public.smarttag_clean(x) is not null

      union all
      select 'İhracat: '||public.smarttag_clean(x),42,200+ord
      from unnest(coalesce(new.export_markets,'{}'::text[])) with ordinality as u(x,ord)
      where public.smarttag_clean(x) is not null

      union all
      select public.smarttag_clean(x),50,300+ord
      from unnest(coalesce(new.manual_smart_tags,'{}'::text[])) with ordinality as u(x,ord)
      where public.smarttag_clean(x) is not null
    ) candidates
    where label is not null and char_length(label) between 2 and 80
    order by lower(label),priority,ord
  ) dedup;

  new.smart_tags:=coalesce(tags[1:24],'{}'::text[]);
  return new;
end $$;

drop trigger if exists trg_market_post_smart_tags on public.market_posts;
create trigger trg_market_post_smart_tags
before insert or update of
  kind,presentation_type,category,hs_code,country,city,origin_country,
  target_markets,export_markets,commercial_model,lead_time_days,verification_note,manual_smart_tags
on public.market_posts
for each row execute function public.derive_market_post_smart_tags();

-- Backfill existing Phase 1 opportunity records through the same deterministic rule.
update public.market_posts set manual_smart_tags=manual_smart_tags;

create or replace function public.set_market_post_manual_smart_tags(p_post uuid,p_tags text[])
returns text[]
language plpgsql security definer
set search_path=public
as $$
declare
  cleaned text[];
  result_tags text[];
begin
  if p_post is null then raise exception 'post required'; end if;
  cleaned:=coalesce(array(
    select label
    from (
      select distinct on (lower(public.smarttag_clean(x)))
        public.smarttag_clean(x) as label,ord
      from unnest(coalesce(p_tags,'{}'::text[])) with ordinality as u(x,ord)
      where public.smarttag_clean(x) is not null
        and char_length(public.smarttag_clean(x)) between 2 and 60
      order by lower(public.smarttag_clean(x)),ord
    ) d order by ord limit 8
  ),'{}'::text[]);

  update public.market_posts
  set manual_smart_tags=cleaned
  where id=p_post and company_id=public.current_company_id() and created_by=auth.uid()
  returning smart_tags into result_tags;

  if not found then raise exception 'not authorized'; end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_smart_tags_updated','market_post',p_post,
    jsonb_build_object('manual_tags',cleaned,'effective_tags',result_tags));

  return result_tags;
end $$;

-- Saved-search matching now sees SmartTags as explainable keyword signals.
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
    array_to_string(coalesce(p.export_markets,'{}'::text[]),' '),
    array_to_string(coalesce(p.smart_tags,'{}'::text[]),' ')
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
          'code','keywords','label',matched_count||'/'||token_count||' arama terimi / SmartTag eşleşiyor','points',query_score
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

-- Source-demand SmartTags add an explainable overlap score to internal sourcing.
create or replace function public.sourcing_project_candidates(p_project uuid,p_limit integer default 50)
returns table(
  candidate_post_id uuid,kind text,category text,title text,description text,quantity numeric,unit text,
  city text,delivery_date date,offer_deadline date,published_at timestamptz,relevance_score integer
)
language plpgsql stable security definer set search_path=public
as $$
declare pr public.sourcing_projects; src_hs text; src_tags text[];
begin
  select * into pr from public.sourcing_projects where id=p_project;
  if pr.id is null or not public.is_company_member(pr.company_id) then raise exception 'not authorized'; end if;
  if pr.source_post_id is not null then
    select hs_code,smart_tags into src_hs,src_tags from public.market_posts where id=pr.source_post_id;
  end if;

  return query
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at,
    least(100,(
      case when pr.category is not null and lower(p.category)=lower(pr.category) then 30
           when pr.category is not null and lower(p.category) like '%'||lower(pr.category)||'%' then 20 else 0 end
      + case when pr.city is not null and lower(p.city)=lower(pr.city) then 10 else 0 end
      + case when pr.query_text is not null and lower(concat_ws(' ',p.title,p.description,array_to_string(p.smart_tags,' '))) like '%'||lower(pr.query_text)||'%' then 20 else 0 end
      + case when src_hs is not null and p.hs_code=src_hs then 25
             when src_hs is not null and p.hs_code is not null
               and char_length(src_hs)>=6 and char_length(p.hs_code)>=6
               and left(src_hs,6)=left(p.hs_code,6) then 16
             else 0 end
      + least(24,4*coalesce((
          select count(*)::integer
          from unnest(coalesce(src_tags,'{}'::text[])) st
          where exists(
            select 1 from unnest(coalesce(p.smart_tags,'{}'::text[])) ct
            where lower(ct)=lower(st)
          )
        ),0))
      + case when exists(
          select 1 from public.company_category_verifications cv
          where cv.company_id=p.company_id and cv.status='verified'
            and (cv.expires_at is null or cv.expires_at>clock_timestamp())
            and (
              cv.category_key=lower(regexp_replace(trim(p.category),'\s+',' ','g'))
              or lower(p.category) like '%'||cv.category_key||'%'
              or cv.category_key like '%'||lower(p.category)||'%'
            )
        ) then 8 else 0 end
      + case when exists(
          select 1 from public.company_trade_signals ts
          where ts.company_id=p.company_id and ts.status='verified'
            and ts.direction in ('export','both')
            and (ts.expires_at is null or ts.expires_at>clock_timestamp())
            and (
              p.hs_code is null or ts.hs_code is null or ts.hs_code=p.hs_code
              or (char_length(ts.hs_code)>=6 and char_length(p.hs_code)>=6 and left(ts.hs_code,6)=left(p.hs_code,6))
            )
        ) then 8 else 0 end
    ))::integer as relevance_score
  from public.market_posts p
  where p.status='active' and p.company_id<>pr.company_id and p.kind=pr.target_kind
    and (pr.category is null or lower(p.category) like '%'||lower(pr.category)||'%'
      or exists(select 1 from unnest(p.smart_tags) t where lower(t) like '%'||lower(pr.category)||'%'))
    and (pr.city is null or lower(p.city)=lower(pr.city))
    and (
      pr.query_text is null
      or lower(p.title) like '%'||lower(pr.query_text)||'%'
      or lower(p.description) like '%'||lower(pr.query_text)||'%'
      or lower(p.category) like '%'||lower(pr.query_text)||'%'
      or exists(select 1 from unnest(p.smart_tags) t where lower(t) like '%'||lower(pr.query_text)||'%')
    )
  order by relevance_score desc,p.published_at desc
  limit least(greatest(coalesce(p_limit,50),1),100);
end $$;

drop function if exists public.public_market_post_detail(uuid);
create function public.public_market_post_detail(p_id uuid)
returns table(
  id uuid,kind text,category text,title text,description text,quantity numeric,unit text,city text,country text,
  delivery_date date,offer_deadline date,published_at timestamptz,
  presentation_type text,commercial_model text,price numeric,currency text,
  minimum_order numeric,minimum_order_unit text,lead_time_days integer,target_markets text[],verification_note text,
  technical_requirements text,budget_min numeric,budget_max numeric,quality_score integer,
  hs_code text,origin_country text,export_markets text[],smart_tags text[],
  cover_media_path text,cover_media_type text,media jsonb
)
language sql stable security definer set search_path=public as $$
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.country,
         p.delivery_date,p.offer_deadline,p.published_at,p.presentation_type,p.commercial_model,p.price,p.currency,
         p.minimum_order,p.minimum_order_unit,p.lead_time_days,p.target_markets,p.verification_note,
         p.technical_requirements,p.budget_min,p.budget_max,p.quality_score,
         p.hs_code,p.origin_country,p.export_markets,p.smart_tags,
         p.cover_media_path,p.cover_media_type,
         coalesce((
           select jsonb_agg(jsonb_build_object('path',m.storage_path,'type',m.media_type,'order',m.sort_order) order by m.sort_order)
           from public.market_post_media m where m.post_id=p.id
         ),'[]'::jsonb)
  from public.market_posts p
  where p.id=p_id and p.status='active'
$$;

drop function if exists public.public_discovery_feed(integer);
create function public.public_discovery_feed(p_limit integer default 80)
returns table(
  item_type text,module text,item_id uuid,title text,subtitle text,city text,urgency text,
  public_status text,price numeric,currency text,created_at timestamptz,
  cover_media_path text,cover_media_type text,presentation_type text,commercial_model text,
  minimum_order numeric,minimum_order_unit text,lead_time_days integer,target_markets text[],smart_tags text[]
)
language sql stable security definer set search_path=public
as $$
with feed(
  item_type,module,item_id,title,subtitle,city,urgency,public_status,price,currency,created_at,
  cover_media_path,cover_media_type,presentation_type,commercial_model,
  minimum_order,minimum_order_unit,lead_time_days,target_markets,smart_tags
) as (
  select 'ilan'::text,'devir'::text,l.id,l.title::text,
    concat_ws(' · ',
      case l.category when 'machine' then 'Makine' when 'industrial_electronics' then 'Endüstriyel Elektronik'
        when 'test_measurement' then 'Test / Ölçüm' when 'surplus_spare' then 'Fazla Stok / Yedek Parça'
        when 'lot_line' then 'Lot / Hat' else 'Devir' end,
      case l.condition when 'unused' then 'Kullanılmamış' when 'working' then 'Çalışıyor'
        when 'tested' then 'Test edilmiş' when 'untested' then 'Test edilmedi' when 'faulty' then 'Arızalı'
        when 'incomplete' then 'Eksik parçalı' when 'for_parts' then 'Parça amaçlı' else null end
    )::text,l.city::text,null::text,'Yayında'::text,l.asking_price,l.currency::text,
    coalesce(l.published_at,l.created_at),null::text,null::text,'other'::text,
    case when l.asking_price is null then 'contact'::text else 'fixed_price'::text end,
    null::numeric,null::text,null::integer,'{}'::text[],'{}'::text[]
  from public.transfer_listings l where l.status='published'

  union all
  select 'talep'::text,'servis'::text,r.id,
    (coalesce(nullif(d.category,''),'Endüstriyel elektronik') || ' servis talebi')::text,
    (case r.urgency when 'production_stopped' then 'Üretim durdu · hızlı çözüm aranıyor'
      when 'urgent' then 'Acil servis ihtiyacı' else 'Servis ihtiyacı' end)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'quotes_received' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at,null::text,null::text,'service'::text,'quote'::text,
    null::numeric,null::text,null::integer,'{}'::text[],'{}'::text[]
  from public.repair_requests r left join public.devices d on d.id=r.device_id
  where r.status in ('open','quotes_received')

  union all
  select 'talep'::text,'kirala'::text,r.id,(r.item_category || ' kiralama talebi')::text,
    (r.quantity::text || ' adet · ' || r.starts_on::text || ' → ' || r.ends_on::text)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'offered' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at,null::text,null::text,'other'::text,'quote'::text,
    r.quantity::numeric,'adet'::text,null::integer,'{}'::text[],'{}'::text[]
  from public.rental_requests r where r.status in ('open','offered')

  union all
  select case when p.kind in ('goods_demand','service_demand') then 'talep'::text else 'sunum'::text end,
    'market'::text,p.id,p.title::text,
    concat_ws(' · ',
      case p.kind when 'goods_demand' then 'Ürün Talebi' when 'goods_supply' then 'Ürün Sunumu'
        when 'service_demand' then 'Hizmet Talebi' when 'service_supply' then 'Hizmet Sunumu' end,
      p.category,nullif(p.country,'')
    )::text,
    p.city::text,null::text,'Aktif'::text,
    case when p.commercial_model in ('fixed_price','starting_from') then p.price else null end,
    case when p.commercial_model in ('fixed_price','starting_from') then p.currency else null end,
    p.published_at,p.cover_media_path,p.cover_media_type,p.presentation_type,p.commercial_model,
    p.minimum_order,p.minimum_order_unit,p.lead_time_days,p.target_markets,p.smart_tags
  from public.market_posts p where p.status='active'
)
select * from feed order by created_at desc limit least(greatest(coalesce(p_limit,80),1),100)
$$;

revoke execute on function public.smarttag_clean(text),
  public.derive_market_post_smart_tags()
from public,anon,authenticated;

revoke execute on function public.set_market_post_manual_smart_tags(uuid,text[]) from public,anon;
grant execute on function public.set_market_post_manual_smart_tags(uuid,text[]) to authenticated;

revoke execute on function public.public_market_post_detail(uuid),public.public_discovery_feed(integer) from public;
grant execute on function public.public_market_post_detail(uuid),public.public_discovery_feed(integer) to anon,authenticated;

commit;
