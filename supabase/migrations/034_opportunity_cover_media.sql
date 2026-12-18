-- WEONDU Fırsatlar — optional public cover media
begin;

alter table public.market_posts
  add column if not exists cover_media_path text,
  add column if not exists cover_media_type text;

alter table public.market_posts
  drop constraint if exists market_posts_cover_media_type_check;
alter table public.market_posts
  add constraint market_posts_cover_media_type_check
  check (cover_media_type is null or cover_media_type in ('image','video','document'));

insert into storage.buckets(id,name,public)
values('opportunity-media','opportunity-media',true)
on conflict(id) do update set public=true;

drop policy if exists opportunity_media_insert on storage.objects;
create policy opportunity_media_insert on storage.objects
for insert to authenticated
with check (
  bucket_id='opportunity-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
);

drop policy if exists opportunity_media_delete on storage.objects;
create policy opportunity_media_delete on storage.objects
for delete to authenticated
using (
  bucket_id='opportunity-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
);

create or replace function public.create_market_post_v2(
  p_kind text,p_category text,p_title text,p_description text,p_quantity numeric,p_unit text,
  p_city text,p_delivery_date date,p_offer_deadline date,p_cover_media_path text,p_cover_media_type text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; v uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'not authorized'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  if p_kind not in ('goods_demand','goods_supply','service_demand','service_supply')
    or p_category is null or char_length(trim(p_category)) not between 2 and 120
    or p_title is null or char_length(trim(p_title)) not between 3 and 220
    or p_description is null or char_length(trim(p_description)) not between 10 and 8000
    or (p_quantity is not null and p_quantity<=0)
    or char_length(coalesce(p_unit,''))>40
    or p_city is null or char_length(trim(p_city)) not between 2 and 100
    or (p_offer_deadline is not null and p_offer_deadline<current_date)
  then raise exception 'invalid market post'; end if;

  if p_cover_media_path is not null then
    if p_cover_media_type not in ('image','video','document')
       or split_part(p_cover_media_path,'/',1)<>auth.uid()::text
       or not exists(select 1 from storage.objects o where o.bucket_id='opportunity-media' and o.name=p_cover_media_path and o.owner_id=auth.uid()::text)
    then raise exception 'invalid opportunity media'; end if;
  elsif p_cover_media_type is not null then
    raise exception 'media type without media';
  end if;

  insert into public.market_posts(
    operation_id,company_id,created_by,kind,category,title,description,quantity,unit,city,delivery_date,offer_deadline,
    cover_media_path,cover_media_type
  ) values(
    gen_random_uuid(),c,auth.uid(),p_kind,trim(p_category),trim(p_title),trim(p_description),p_quantity,
    nullif(trim(coalesce(p_unit,'')),''),trim(p_city),p_delivery_date,p_offer_deadline,p_cover_media_path,p_cover_media_type
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_post_created','market_post',v,jsonb_build_object('kind',p_kind,'has_media',p_cover_media_path is not null));
  return v;
end $$;

revoke execute on function public.create_market_post_v2(text,text,text,text,numeric,text,text,date,date,text,text) from public,anon;
grant execute on function public.create_market_post_v2(text,text,text,text,numeric,text,text,date,date,text,text) to authenticated;

drop function if exists public.public_market_post_detail(uuid);
create function public.public_market_post_detail(p_id uuid)
returns table(
  id uuid,kind text,category text,title text,description text,quantity numeric,unit text,city text,
  delivery_date date,offer_deadline date,published_at timestamptz,cover_media_path text,cover_media_type text
)
language sql stable security definer set search_path=public as $$
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at,
         p.cover_media_path,p.cover_media_type
  from public.market_posts p where p.id=p_id and p.status='active'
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
      case p.kind when 'goods_demand' then 'Mal Talebi' when 'goods_supply' then 'Mal Sunumu'
        when 'service_demand' then 'Hizmet Talebi' when 'service_supply' then 'Hizmet Sunumu' end,
      p.category,
      case when p.quantity is not null then p.quantity::text || coalesce(' '||p.unit,'') else null end
    )::text,
    p.city::text,null::text,'Aktif'::text,null::numeric,null::text,p.published_at,
    p.cover_media_path,p.cover_media_type
  from public.market_posts p where p.status='active'
)
select * from feed order by created_at desc limit least(greatest(coalesce(p_limit,60),1),100)
$$;
revoke execute on function public.public_discovery_feed(integer) from public;
grant execute on function public.public_discovery_feed(integer) to anon,authenticated;

commit;