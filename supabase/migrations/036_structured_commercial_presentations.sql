-- WEONDU structured commercial presentation fields
begin;

alter table public.market_posts
  add column if not exists presentation_type text not null default 'other',
  add column if not exists country text not null default 'TÜRKİYE',
  add column if not exists commercial_model text not null default 'quote',
  add column if not exists price numeric(16,2),
  add column if not exists currency text not null default 'USD',
  add column if not exists minimum_order numeric(16,3),
  add column if not exists minimum_order_unit text,
  add column if not exists lead_time_days integer,
  add column if not exists target_markets text[] not null default '{}'::text[],
  add column if not exists verification_note text;

alter table public.market_posts drop constraint if exists market_presentation_type_check;
alter table public.market_posts add constraint market_presentation_type_check
  check(presentation_type in ('product','service','distributorship','investment','technology','property','logistics','procurement','other'));

alter table public.market_posts drop constraint if exists market_commercial_model_check;
alter table public.market_posts add constraint market_commercial_model_check
  check(commercial_model in ('quote','fixed_price','starting_from','negotiable','contact'));

alter table public.market_posts drop constraint if exists market_currency_check;
alter table public.market_posts add constraint market_currency_check
  check(currency in ('TRY','USD','EUR','GBP'));

alter table public.market_posts drop constraint if exists market_price_check;
alter table public.market_posts add constraint market_price_check
  check(price is null or price>0);

alter table public.market_posts drop constraint if exists market_min_order_check;
alter table public.market_posts add constraint market_min_order_check
  check(minimum_order is null or minimum_order>0);

alter table public.market_posts drop constraint if exists market_lead_days_check;
alter table public.market_posts add constraint market_lead_days_check
  check(lead_time_days is null or lead_time_days between 0 and 3650);

alter table public.market_posts drop constraint if exists market_country_len;
alter table public.market_posts add constraint market_country_len
  check(char_length(country) between 2 and 100);

alter table public.market_posts drop constraint if exists market_min_order_unit_len;
alter table public.market_posts add constraint market_min_order_unit_len
  check(minimum_order_unit is null or char_length(minimum_order_unit)<=40);

alter table public.market_posts drop constraint if exists market_target_markets_count;
alter table public.market_posts add constraint market_target_markets_count
  check(cardinality(target_markets)<=20);

alter table public.market_posts drop constraint if exists market_verification_note_len;
alter table public.market_posts add constraint market_verification_note_len
  check(verification_note is null or char_length(verification_note)<=1200);

create index if not exists market_posts_country_status_idx on public.market_posts(country,status);
create index if not exists market_posts_presentation_type_idx on public.market_posts(presentation_type,status);

create or replace function public.create_market_post_v4(
  p_kind text,p_category text,p_title text,p_description text,p_quantity numeric,p_unit text,
  p_city text,p_country text,p_delivery_date date,p_offer_deadline date,
  p_presentation_type text,p_commercial_model text,p_price numeric,p_currency text,
  p_minimum_order numeric,p_minimum_order_unit text,p_lead_time_days integer,
  p_target_markets text[],p_verification_note text,
  p_media_paths text[],p_media_types text[]
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  c uuid; v uuid; media_count integer; i integer;
  cover_path text; cover_type text; normalized_targets text[];
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'not authorized'; end if;

  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  normalized_targets:=coalesce(array(
    select distinct trim(x)
    from unnest(coalesce(p_target_markets,'{}'::text[])) x
    where trim(x)<>''
    limit 20
  ),'{}'::text[]);

  if p_kind not in ('goods_demand','goods_supply','service_demand','service_supply')
    or p_category is null or char_length(trim(p_category)) not between 2 and 120
    or p_title is null or char_length(trim(p_title)) not between 3 and 220
    or p_description is null or char_length(trim(p_description)) not between 10 and 8000
    or (p_quantity is not null and p_quantity<=0)
    or char_length(coalesce(p_unit,''))>40
    or p_city is null or char_length(trim(p_city)) not between 2 and 100
    or p_country is null or char_length(trim(p_country)) not between 2 and 100
    or (p_offer_deadline is not null and p_offer_deadline<current_date)
    or p_presentation_type not in ('product','service','distributorship','investment','technology','property','logistics','procurement','other')
    or p_commercial_model not in ('quote','fixed_price','starting_from','negotiable','contact')
    or (p_price is not null and p_price<=0)
    or p_currency not in ('TRY','USD','EUR','GBP')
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
          where o.bucket_id='opportunity-media'
            and o.name=p_media_paths[i]
            and o.owner_id=auth.uid()::text
        )
      then raise exception 'invalid opportunity media'; end if;
    end loop;
    cover_path:=p_media_paths[1]; cover_type:=p_media_types[1];
  end if;

  insert into public.market_posts(
    operation_id,company_id,created_by,kind,category,title,description,quantity,unit,city,country,
    delivery_date,offer_deadline,presentation_type,commercial_model,price,currency,
    minimum_order,minimum_order_unit,lead_time_days,target_markets,verification_note,
    cover_media_path,cover_media_type
  ) values(
    gen_random_uuid(),c,auth.uid(),p_kind,trim(p_category),trim(p_title),trim(p_description),p_quantity,
    nullif(trim(coalesce(p_unit,'')),''),trim(p_city),trim(p_country),
    p_delivery_date,p_offer_deadline,p_presentation_type,p_commercial_model,p_price,p_currency,
    p_minimum_order,nullif(trim(coalesce(p_minimum_order_unit,'')),''),p_lead_time_days,normalized_targets,
    nullif(trim(coalesce(p_verification_note,'')),''),cover_path,cover_type
  ) returning id into v;

  if media_count>0 then
    for i in 1..media_count loop
      insert into public.market_post_media(post_id,storage_path,media_type,sort_order)
      values(v,p_media_paths[i],p_media_types[i],i-1);
    end loop;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_post_created','market_post',v,
    jsonb_build_object('kind',p_kind,'presentation_type',p_presentation_type,'commercial_model',p_commercial_model,'media_count',media_count));

  return v;
end $$;

revoke execute on function public.create_market_post_v4(
  text,text,text,text,numeric,text,text,text,date,date,text,text,numeric,text,numeric,text,integer,text[],text,text[],text[]
) from public,anon;
grant execute on function public.create_market_post_v4(
  text,text,text,text,numeric,text,text,text,date,date,text,text,numeric,text,numeric,text,integer,text[],text,text[],text[]
) to authenticated;

drop function if exists public.public_market_post_detail(uuid);
create function public.public_market_post_detail(p_id uuid)
returns table(
  id uuid,kind text,category text,title text,description text,quantity numeric,unit text,city text,country text,
  delivery_date date,offer_deadline date,published_at timestamptz,
  presentation_type text,commercial_model text,price numeric,currency text,
  minimum_order numeric,minimum_order_unit text,lead_time_days integer,target_markets text[],verification_note text,
  cover_media_path text,cover_media_type text,media jsonb
)
language sql stable security definer set search_path=public as $$
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.country,
         p.delivery_date,p.offer_deadline,p.published_at,p.presentation_type,p.commercial_model,p.price,p.currency,
         p.minimum_order,p.minimum_order_unit,p.lead_time_days,p.target_markets,p.verification_note,
         p.cover_media_path,p.cover_media_type,
         coalesce((
           select jsonb_agg(jsonb_build_object('path',m.storage_path,'type',m.media_type,'order',m.sort_order) order by m.sort_order)
           from public.market_post_media m where m.post_id=p.id
         ),'[]'::jsonb)
  from public.market_posts p
  where p.id=p_id and p.status='active'
$$;
revoke execute on function public.public_market_post_detail(uuid) from public;
grant execute on function public.public_market_post_detail(uuid) to anon,authenticated;

drop function if exists public.public_discovery_feed(integer);
create function public.public_discovery_feed(p_limit integer default 60)
returns table(
  item_type text,module text,item_id uuid,title text,subtitle text,city text,urgency text,
  public_status text,price numeric,currency text,created_at timestamptz,cover_media_path text,cover_media_type text
)
language sql stable security definer set search_path=public as $$
with feed as (
  select 'ilan'::text as item_type,'devir'::text as module,l.id as item_id,l.title::text as title,
    concat_ws(' · ',
      case l.category when 'machine' then 'Makine' when 'industrial_electronics' then 'Endüstriyel Elektronik'
        when 'test_measurement' then 'Test / Ölçüm' when 'surplus_spare' then 'Fazla Stok / Yedek Parça'
        when 'lot_line' then 'Lot / Hat' else 'Devir' end,
      case l.condition when 'unused' then 'Kullanılmamış' when 'working' then 'Çalışıyor'
        when 'tested' then 'Test edilmiş' when 'untested' then 'Test edilmedi' when 'faulty' then 'Arızalı'
        when 'incomplete' then 'Eksik parçalı' when 'for_parts' then 'Parça amaçlı' else null end
    )::text as subtitle,
    l.city::text as city,null::text as urgency,'Yayında'::text as public_status,
    l.asking_price as price,l.currency::text as currency,coalesce(l.published_at,l.created_at) as created_at,
    null::text as cover_media_path,null::text as cover_media_type
  from public.transfer_listings l where l.status='published'

  union all
  select 'talep'::text,'servis'::text,r.id,
    (coalesce(nullif(d.category,''),'Endüstriyel elektronik') || ' servis talebi')::text,
    (case r.urgency when 'production_stopped' then 'Üretim durdu · hızlı çözüm aranıyor'
      when 'urgent' then 'Acil servis ihtiyacı' else 'Servis ihtiyacı' end)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'quotes_received' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at,null::text,null::text
  from public.repair_requests r left join public.devices d on d.id=r.device_id
  where r.status in ('open','quotes_received')

  union all
  select 'talep'::text,'kirala'::text,r.id,(r.item_category || ' kiralama talebi')::text,
    (r.quantity::text || ' adet · ' || r.starts_on::text || ' → ' || r.ends_on::text)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'offered' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at,null::text,null::text
  from public.rental_requests r where r.status in ('open','offered')

  union all
  select case when p.kind in ('goods_demand','service_demand') then 'talep'::text else 'sunum'::text end,
    'market'::text,p.id,p.title::text,
    concat_ws(' · ',
      case p.kind when 'goods_demand' then 'Ürün Talebi' when 'goods_supply' then 'Ürün Sunumu'
        when 'service_demand' then 'Hizmet Talebi' when 'service_supply' then 'Hizmet Sunumu' end,
      p.category,
      nullif(p.country,''),
      case when p.minimum_order is not null then 'Min. '||p.minimum_order::text||coalesce(' '||p.minimum_order_unit,'') else null end
    )::text,
    p.city::text,null::text,'Aktif'::text,
    case when p.commercial_model in ('fixed_price','starting_from') then p.price else null end,
    case when p.commercial_model in ('fixed_price','starting_from') then p.currency else null end,
    p.published_at,p.cover_media_path,p.cover_media_type
  from public.market_posts p where p.status='active'
)
select * from feed order by created_at desc limit least(greatest(coalesce(p_limit,60),1),100)
$$;
revoke execute on function public.public_discovery_feed(integer) from public;
grant execute on function public.public_discovery_feed(integer) to anon,authenticated;

commit;
