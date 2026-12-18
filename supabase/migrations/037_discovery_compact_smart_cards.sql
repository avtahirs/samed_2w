-- WEONDU Keşfet — compact smart-card metadata
begin;

drop function if exists public.public_discovery_feed(integer);

create function public.public_discovery_feed(p_limit integer default 80)
returns table(
  item_type text,
  module text,
  item_id uuid,
  title text,
  subtitle text,
  city text,
  urgency text,
  public_status text,
  price numeric,
  currency text,
  created_at timestamptz,
  cover_media_path text,
  cover_media_type text,
  presentation_type text,
  commercial_model text,
  minimum_order numeric,
  minimum_order_unit text,
  lead_time_days integer,
  target_markets text[]
)
language sql
stable
security definer
set search_path=public
as $$
with feed as (
  select
    'ilan'::text as item_type,
    'devir'::text as module,
    l.id as item_id,
    l.title::text as title,
    concat_ws(' · ',
      case l.category
        when 'machine' then 'Makine'
        when 'industrial_electronics' then 'Endüstriyel Elektronik'
        when 'test_measurement' then 'Test / Ölçüm'
        when 'surplus_spare' then 'Fazla Stok / Yedek Parça'
        when 'lot_line' then 'Lot / Hat'
        else 'Devir'
      end,
      case l.condition
        when 'unused' then 'Kullanılmamış'
        when 'working' then 'Çalışıyor'
        when 'tested' then 'Test edilmiş'
        when 'untested' then 'Test edilmedi'
        when 'faulty' then 'Arızalı'
        when 'incomplete' then 'Eksik parçalı'
        when 'for_parts' then 'Parça amaçlı'
        else null
      end
    )::text as subtitle,
    l.city::text as city,
    null::text as urgency,
    'Yayında'::text as public_status,
    l.asking_price as price,
    l.currency::text as currency,
    coalesce(l.published_at,l.created_at) as created_at,
    null::text as cover_media_path,
    null::text as cover_media_type,
    'other'::text as presentation_type,
    case when l.asking_price is null then 'contact'::text else 'fixed_price'::text end as commercial_model,
    null::numeric as minimum_order,
    null::text as minimum_order_unit,
    null::integer as lead_time_days,
    '{}'::text[] as target_markets
  from public.transfer_listings l
  where l.status='published'

  union all

  select
    'talep'::text,
    'servis'::text,
    r.id,
    (coalesce(nullif(d.category,''),'Endüstriyel elektronik') || ' servis talebi')::text,
    (case r.urgency
      when 'production_stopped' then 'Üretim durdu · hızlı çözüm aranıyor'
      when 'urgent' then 'Acil servis ihtiyacı'
      else 'Servis ihtiyacı'
    end)::text,
    r.city::text,
    r.urgency::text,
    (case r.status
      when 'open' then 'Teklif bekliyor'
      when 'quotes_received' then 'Teklif alıyor'
      else 'Aktif'
    end)::text,
    null::numeric,
    null::text,
    r.created_at,
    null::text,
    null::text,
    'service'::text,
    'quote'::text,
    null::numeric,
    null::text,
    null::integer,
    '{}'::text[]
  from public.repair_requests r
  left join public.devices d on d.id=r.device_id
  where r.status in ('open','quotes_received')

  union all

  select
    'talep'::text,
    'kirala'::text,
    r.id,
    (r.item_category || ' kiralama talebi')::text,
    (r.quantity::text || ' adet · ' || r.starts_on::text || ' → ' || r.ends_on::text)::text,
    r.city::text,
    r.urgency::text,
    (case r.status
      when 'open' then 'Teklif bekliyor'
      when 'offered' then 'Teklif alıyor'
      else 'Aktif'
    end)::text,
    null::numeric,
    null::text,
    r.created_at,
    null::text,
    null::text,
    'other'::text,
    'quote'::text,
    r.quantity::numeric,
    'adet'::text,
    null::integer,
    '{}'::text[]
  from public.rental_requests r
  where r.status in ('open','offered')

  union all

  select
    case when p.kind in ('goods_demand','service_demand') then 'talep'::text else 'sunum'::text end,
    'market'::text,
    p.id,
    p.title::text,
    concat_ws(' · ',
      case p.kind
        when 'goods_demand' then 'Ürün Talebi'
        when 'goods_supply' then 'Ürün Sunumu'
        when 'service_demand' then 'Hizmet Talebi'
        when 'service_supply' then 'Hizmet Sunumu'
      end,
      p.category,
      nullif(p.country,'')
    )::text,
    p.city::text,
    null::text,
    'Aktif'::text,
    case when p.commercial_model in ('fixed_price','starting_from') then p.price else null end,
    case when p.commercial_model in ('fixed_price','starting_from') then p.currency else null end,
    p.published_at,
    p.cover_media_path,
    p.cover_media_type,
    p.presentation_type,
    p.commercial_model,
    p.minimum_order,
    p.minimum_order_unit,
    p.lead_time_days,
    p.target_markets
  from public.market_posts p
  where p.status='active'
)
select *
from feed
order by created_at desc
limit least(greatest(coalesce(p_limit,80),1),100)
$$;

revoke execute on function public.public_discovery_feed(integer) from public;
grant execute on function public.public_discovery_feed(integer) to anon,authenticated;

commit;
