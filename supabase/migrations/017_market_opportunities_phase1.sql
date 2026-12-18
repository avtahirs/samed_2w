begin;

insert into public.weondu_modules(code,name,status,sort_order)
values('market','WEONDU Fırsatlar','active',15)
on conflict(code) do update set name=excluded.name,status=excluded.status,sort_order=excluded.sort_order;

create table public.market_posts(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null,
  module_code text not null default 'market' references public.weondu_modules(code),
  company_id uuid not null references public.companies(id),
  created_by uuid not null references public.profiles(id),
  kind text not null check(kind in ('goods_demand','goods_supply','service_demand','service_supply')),
  category text not null,
  title text not null,
  description text not null,
  quantity numeric(16,3),
  unit text,
  city text not null,
  delivery_date date,
  offer_deadline date,
  status text not null default 'active' check(status in ('active','matched','completed','withdrawn','suspended')),
  published_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint market_module_only check(module_code='market'),
  constraint market_operation_identity check(operation_id=id),
  constraint market_operation_fk foreign key(operation_id,company_id,module_code)
    references public.core_operations(id,company_id,module_code),
  constraint market_category_len check(char_length(category) between 2 and 120),
  constraint market_title_len check(char_length(title) between 3 and 220),
  constraint market_description_len check(char_length(description) between 10 and 8000),
  constraint market_quantity_positive check(quantity is null or quantity>0),
  constraint market_unit_len check(unit is null or char_length(unit)<=40),
  constraint market_city_len check(char_length(city) between 2 and 100)
);

create table public.market_responses(
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.market_posts(id) on delete cascade,
  company_id uuid not null references public.companies(id),
  created_by uuid not null references public.profiles(id),
  response_kind text not null default 'offer' check(response_kind in ('offer','interest')),
  amount numeric(16,2),
  currency text not null default 'TRY' check(currency in ('TRY','USD','EUR')),
  lead_time_days integer,
  note text,
  status text not null default 'submitted' check(status in ('submitted','accepted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(post_id,company_id),
  constraint market_response_amount check((response_kind='offer' and amount is not null and amount>0) or (response_kind='interest' and amount is null)),
  constraint market_response_lead check(lead_time_days is null or lead_time_days between 0 and 3650),
  constraint market_response_note_len check(note is null or char_length(note)<=4000)
);

create index market_posts_status_kind_created_idx on public.market_posts(status,kind,created_at desc);
create index market_posts_company_created_idx on public.market_posts(company_id,created_at desc);
create index market_posts_city_idx on public.market_posts(city,status);
create index market_responses_post_status_idx on public.market_responses(post_id,status,created_at desc);
create index market_responses_company_idx on public.market_responses(company_id,created_at desc);

alter table public.market_posts enable row level security;
alter table public.market_responses enable row level security;

create or replace function public.owns_market_post(p_post uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.market_posts p where p.id=p_post and public.is_company_member(p.company_id))
$$;

create policy market_posts_read on public.market_posts
for select to authenticated using(
  public.is_active_user() and (status='active' or public.is_admin() or public.is_company_member(company_id))
);

create policy market_responses_read on public.market_responses
for select to authenticated using(
  public.is_active_user() and (
    public.is_admin()
    or public.is_company_member(company_id)
    or public.owns_market_post(post_id)
  )
);

revoke all on public.market_posts,public.market_responses from anon,authenticated;
grant select on public.market_posts,public.market_responses to authenticated;

create or replace function public.sync_market_operation()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='INSERT' then
    new.module_code:='market';
    new.operation_id:=new.id;
    insert into public.core_operations(id,module_code,company_id,created_by,status,created_at)
    values(new.id,'market',new.company_id,new.created_by,new.status,new.created_at);
  else
    if new.company_id<>old.company_id or new.module_code<>old.module_code
       or new.created_by<>old.created_by or new.operation_id<>old.operation_id
    then raise exception 'operation identity is immutable'; end if;
    update public.core_operations set status=new.status,updated_at=clock_timestamp()
    where id=new.operation_id;
  end if;
  new.updated_at:=clock_timestamp();
  return new;
end $$;

create trigger sync_market_operation before insert or update on public.market_posts
for each row execute function public.sync_market_operation();

create or replace function public.create_market_post(
  p_kind text,p_category text,p_title text,p_description text,p_quantity numeric,p_unit text,
  p_city text,p_delivery_date date,p_offer_deadline date
) returns uuid
language plpgsql security definer set search_path=public as $$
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

  insert into public.market_posts(
    operation_id,company_id,created_by,kind,category,title,description,quantity,unit,city,delivery_date,offer_deadline
  ) values(
    gen_random_uuid(),c,auth.uid(),p_kind,trim(p_category),trim(p_title),trim(p_description),p_quantity,
    nullif(trim(coalesce(p_unit,'')),''),trim(p_city),p_delivery_date,p_offer_deadline
  ) returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_post_created','market_post',v,jsonb_build_object('kind',p_kind));

  return v;
end $$;

create or replace function public.submit_market_response(
  p_post uuid,p_response_kind text,p_amount numeric,p_currency text,p_lead_time_days integer,p_note text
) returns uuid
language plpgsql security definer set search_path=public as $$
declare c uuid; owner_company uuid; v uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'not authorized'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;
  select company_id into owner_company from public.market_posts where id=p_post and status='active' for update;
  if owner_company is null then raise exception 'post not available'; end if;
  if owner_company=c then raise exception 'own post response not allowed'; end if;
  if p_response_kind not in ('offer','interest')
    or (p_response_kind='offer' and (p_amount is null or p_amount<=0))
    or (p_response_kind='interest' and p_amount is not null)
    or p_currency not in ('TRY','USD','EUR')
    or (p_lead_time_days is not null and p_lead_time_days not between 0 and 3650)
    or char_length(coalesce(p_note,''))>4000
  then raise exception 'invalid response'; end if;

  insert into public.market_responses(post_id,company_id,created_by,response_kind,amount,currency,lead_time_days,note)
  values(p_post,c,auth.uid(),p_response_kind,p_amount,p_currency,p_lead_time_days,nullif(trim(coalesce(p_note,'')),''))
  on conflict(post_id,company_id) do update
  set created_by=auth.uid(),response_kind=excluded.response_kind,amount=excluded.amount,currency=excluded.currency,
      lead_time_days=excluded.lead_time_days,note=excluded.note,status='submitted',updated_at=clock_timestamp()
  returning id into v;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_response','Yeni teklif / ilgi','Fırsat kaydınıza yeni bir yanıt geldi.','market_post',p_post
  from public.company_members cm
  where cm.company_id=owner_company and cm.user_id<>auth.uid();

  return v;
end $$;

create or replace function public.withdraw_market_response(p_response uuid)
returns void language plpgsql security definer set search_path=public as $$
declare c uuid;
begin
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  update public.market_responses r set status='withdrawn',updated_at=clock_timestamp()
  where r.id=p_response and r.company_id=c and r.status='submitted'
    and exists(select 1 from public.market_posts p where p.id=r.post_id and p.status='active');
  if not found then raise exception 'response cannot be withdrawn'; end if;
end $$;

create or replace function public.accept_market_response(p_response uuid)
returns void language plpgsql security definer set search_path=public as $$
declare r public.market_responses; p public.market_posts;
begin
  select * into r from public.market_responses where id=p_response for update;
  if r.id is null or r.status<>'submitted' then raise exception 'response not available'; end if;
  select * into p from public.market_posts where id=r.post_id for update;
  if p.id is null or p.status<>'active' or not public.is_company_member(p.company_id)
  then raise exception 'not authorized'; end if;

  update public.market_responses
  set status=case when id=r.id then 'accepted' else 'rejected' end,updated_at=clock_timestamp()
  where post_id=p.id and status='submitted';

  update public.market_posts set status='matched' where id=p.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_match','Teklifiniz kabul edildi','WEONDU Fırsatlar yanıtınız kabul edildi.','market_post',p.id
  from public.company_members cm where cm.company_id=r.company_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_response_accepted','market_post',p.id,jsonb_build_object('response_id',r.id));
end $$;

create or replace function public.complete_market_post(p_post uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  update public.market_posts set status='completed'
  where id=p_post and status='matched' and (public.is_admin() or public.is_company_member(company_id));
  if not found then raise exception 'post cannot be completed'; end if;
end $$;

create or replace function public.withdraw_market_post(p_post uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  update public.market_posts set status='withdrawn'
  where id=p_post and status='active' and public.is_company_member(company_id);
  if not found then raise exception 'post cannot be withdrawn'; end if;
  update public.market_responses set status='rejected',updated_at=clock_timestamp()
  where post_id=p_post and status='submitted';
end $$;

create or replace function public.admin_set_market_post_status(p_post uuid,p_status text)
returns void language plpgsql security definer set search_path=public as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_status not in ('active','suspended') then raise exception 'invalid status'; end if;
  update public.market_posts set status=p_status where id=p_post and status in ('active','suspended');
  if not found then raise exception 'post not available'; end if;
end $$;

create or replace function public.public_market_post_detail(p_id uuid)
returns table(
  id uuid,kind text,category text,title text,description text,quantity numeric,unit text,city text,
  delivery_date date,offer_deadline date,published_at timestamptz
)
language sql stable security definer set search_path=public as $$
  select p.id,p.kind,p.category,p.title,p.description,p.quantity,p.unit,p.city,p.delivery_date,p.offer_deadline,p.published_at
  from public.market_posts p where p.id=p_id and p.status='active'
$$;

create or replace function public.public_discovery_feed(p_limit integer default 60)
returns table(
  item_type text,module text,item_id uuid,title text,subtitle text,city text,urgency text,
  public_status text,price numeric,currency text,created_at timestamptz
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
    l.asking_price as price,l.currency::text as currency,coalesce(l.published_at,l.created_at) as created_at
  from public.transfer_listings l where l.status='published'

  union all
  select 'talep'::text,'servis'::text,r.id,
    (coalesce(nullif(d.category,''),'Endüstriyel elektronik') || ' servis talebi')::text,
    (case r.urgency when 'production_stopped' then 'Üretim durdu · hızlı çözüm aranıyor'
      when 'urgent' then 'Acil servis ihtiyacı' else 'Servis ihtiyacı' end)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'quotes_received' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at
  from public.repair_requests r left join public.devices d on d.id=r.device_id
  where r.status in ('open','quotes_received')

  union all
  select 'talep'::text,'kirala'::text,r.id,(r.item_category || ' kiralama talebi')::text,
    (r.quantity::text || ' adet · ' || r.starts_on::text || ' → ' || r.ends_on::text)::text,
    r.city::text,r.urgency::text,
    (case r.status when 'open' then 'Teklif bekliyor' when 'offered' then 'Teklif alıyor' else 'Aktif' end)::text,
    null::numeric,null::text,r.created_at
  from public.rental_requests r where r.status in ('open','offered')

  union all
  select
    case when p.kind in ('goods_demand','service_demand') then 'talep'::text else 'sunum'::text end,
    'market'::text,p.id,p.title::text,
    concat_ws(' · ',
      case p.kind when 'goods_demand' then 'Mal Talebi' when 'goods_supply' then 'Mal Sunumu'
        when 'service_demand' then 'Hizmet Talebi' when 'service_supply' then 'Hizmet Sunumu' end,
      p.category,
      case when p.quantity is not null then p.quantity::text || coalesce(' '||p.unit,'') else null end
    )::text,
    p.city::text,null::text,'Aktif'::text,null::numeric,null::text,p.published_at
  from public.market_posts p where p.status='active'
)
select * from feed order by created_at desc limit least(greatest(coalesce(p_limit,60),1),100)
$$;

revoke execute on function public.sync_market_operation() from public,anon,authenticated;
revoke execute on function public.owns_market_post(uuid) from public,anon;
grant execute on function public.owns_market_post(uuid) to authenticated;
revoke execute on function public.create_market_post(text,text,text,text,numeric,text,text,date,date) from public,anon;
grant execute on function public.create_market_post(text,text,text,text,numeric,text,text,date,date) to authenticated;
revoke execute on function public.submit_market_response(uuid,text,numeric,text,integer,text) from public,anon;
grant execute on function public.submit_market_response(uuid,text,numeric,text,integer,text) to authenticated;
revoke execute on function public.withdraw_market_response(uuid),public.accept_market_response(uuid),public.complete_market_post(uuid),public.withdraw_market_post(uuid),public.admin_set_market_post_status(uuid,text) from public,anon;
grant execute on function public.withdraw_market_response(uuid),public.accept_market_response(uuid),public.complete_market_post(uuid),public.withdraw_market_post(uuid),public.admin_set_market_post_status(uuid,text) to authenticated;
revoke execute on function public.public_market_post_detail(uuid) from public;
grant execute on function public.public_market_post_detail(uuid) to anon,authenticated;

commit;
