begin;

update public.weondu_modules set status='beta' where code='rental';

create table if not exists public.rental_requests(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null,
  module_code text not null default 'rental' references public.weondu_modules(code),
  company_id uuid not null references public.companies(id),
  created_by uuid not null references public.profiles(id),
  item_category text not null,
  item_name text not null,
  specifications text,
  quantity integer not null default 1 check(quantity between 1 and 10000),
  starts_on date not null,
  ends_on date not null,
  city text not null,
  delivery_address text,
  urgency text not null default 'normal' check(urgency in ('normal','urgent','production_stopped')),
  status text not null default 'open' check(status in ('open','offered','accepted','delivered','returned','cancelled')),
  accepted_provider_id uuid references public.service_providers(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint rental_module_only check(module_code='rental'),
  constraint rental_dates_valid check(ends_on>=starts_on),
  constraint rental_item_category_len check(char_length(item_category) between 2 and 120),
  constraint rental_item_name_len check(char_length(item_name) between 2 and 200),
  constraint rental_specifications_len check(specifications is null or char_length(specifications)<=5000),
  constraint rental_city_len check(char_length(city) between 2 and 100),
  constraint rental_delivery_address_len check(delivery_address is null or char_length(delivery_address)<=700),
  constraint rental_operation_identity check(operation_id=id),
  constraint rental_operation_fk foreign key(operation_id,company_id,module_code)
    references public.core_operations(id,company_id,module_code)
);

create table if not exists public.rental_matches(
  request_id uuid not null references public.rental_requests(id) on delete cascade,
  provider_id uuid not null references public.service_providers(id) on delete cascade,
  status text not null default 'matched' check(status in ('matched','declined')),
  created_at timestamptz not null default now(),
  primary key(request_id,provider_id)
);

create table if not exists public.rental_offers(
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.rental_requests(id) on delete cascade,
  provider_id uuid not null references public.service_providers(id),
  daily_rate numeric(14,2) not null check(daily_rate>0),
  deposit numeric(14,2) not null default 0 check(deposit>=0),
  delivery_fee numeric(14,2) not null default 0 check(delivery_fee>=0),
  delivery_hours integer not null check(delivery_hours between 1 and 8760),
  notes text,
  status text not null default 'submitted' check(status in ('submitted','accepted','rejected','withdrawn')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(request_id,provider_id),
  constraint rental_offer_notes_len check(notes is null or char_length(notes)<=4000)
);

create index if not exists rental_requests_company_created_idx on public.rental_requests(company_id,created_at desc);
create index if not exists rental_requests_status_city_idx on public.rental_requests(status,city,created_at desc);
create index if not exists rental_matches_provider_idx on public.rental_matches(provider_id,status,created_at desc);
create index if not exists rental_offers_request_status_idx on public.rental_offers(request_id,status);
create index if not exists rental_offers_provider_idx on public.rental_offers(provider_id,created_at desc);

alter table public.rental_requests enable row level security;
alter table public.rental_matches enable row level security;
alter table public.rental_offers enable row level security;

create or replace function public.provider_rental_enabled(p_provider uuid)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(
    select 1
    from public.service_providers sp
    join public.provider_module_capabilities c on c.provider_id=sp.id
    where sp.id=p_provider
      and sp.verification_status='verified'
      and c.module_code='rental'
      and c.capability='rental'
      and c.verified=true
  )
$$;

create or replace function public.owns_rental_request(p_request uuid)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(
    select 1 from public.rental_requests r
    where r.id=p_request and public.is_company_member(r.company_id)
  )
$$;

create or replace function public.can_view_rental_request(p_request uuid)
returns boolean language sql stable security definer set search_path=public as $$
  select exists(
    select 1 from public.rental_requests r
    where r.id=p_request and (
      public.is_admin()
      or public.is_company_member(r.company_id)
      or r.accepted_provider_id=public.provider_id_for_user()
      or exists(
        select 1 from public.rental_matches m
        where m.request_id=r.id and m.provider_id=public.provider_id_for_user() and m.status='matched'
      )
    )
  )
$$;

drop policy if exists rental_requests_read on public.rental_requests;
create policy rental_requests_read on public.rental_requests
for select to authenticated using(public.is_active_user() and public.can_view_rental_request(id));

drop policy if exists rental_matches_read on public.rental_matches;
create policy rental_matches_read on public.rental_matches
for select to authenticated using(
  public.is_active_user() and (
    public.is_admin()
    or provider_id=public.provider_id_for_user()
    or public.owns_rental_request(request_id)
  )
);

drop policy if exists rental_offers_read on public.rental_offers;
create policy rental_offers_read on public.rental_offers
for select to authenticated using(
  public.is_active_user() and (
    public.is_admin()
    or provider_id=public.provider_id_for_user()
    or public.owns_rental_request(request_id)
  )
);

revoke all on public.rental_requests,public.rental_matches,public.rental_offers from anon,authenticated;
grant select on public.rental_requests,public.rental_matches,public.rental_offers to authenticated;

create or replace function public.sync_rental_operation()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='INSERT' then
    new.module_code:='rental';
    new.operation_id:=new.id;
    insert into public.core_operations(id,module_code,company_id,created_by,status,created_at)
    values(new.id,'rental',new.company_id,new.created_by,new.status,new.created_at);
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

drop trigger if exists sync_rental_operation on public.rental_requests;
create trigger sync_rental_operation before insert or update on public.rental_requests
for each row execute function public.sync_rental_operation();

create or replace function public.match_rental_request_to_providers(p_request uuid)
returns integer language plpgsql security definer set search_path=public as $$
declare r public.rental_requests; n integer;
begin
  select * into r from public.rental_requests where id=p_request for update;
  if r.id is null then raise exception 'rental request not found'; end if;
  if not (public.is_admin() or public.is_company_member(r.company_id)) then raise exception 'not authorized'; end if;
  if r.status not in ('open','offered') then raise exception 'request not matchable'; end if;

  insert into public.rental_matches(request_id,provider_id)
  select r.id,sp.id
  from public.service_providers sp
  join public.provider_module_capabilities c
    on c.provider_id=sp.id and c.module_code='rental' and c.capability='rental' and c.verified=true
  where sp.verification_status='verified'
    and (coalesce(array_length(sp.cities,1),0)=0 or r.city=any(sp.cities))
  on conflict do nothing;

  get diagnostics n=row_count;
  return n;
end $$;

create or replace function public.create_rental_request(
  p_category text,p_item_name text,p_specifications text,p_quantity integer,
  p_starts_on date,p_ends_on date,p_city text,p_delivery_address text,p_urgency text
) returns uuid
language plpgsql security definer set search_path=public as $$
declare c uuid; r uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role='customer' and is_active)
    then raise exception 'not authorized'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;
  if p_category is null or char_length(trim(p_category)) not between 2 and 120
    or p_item_name is null or char_length(trim(p_item_name)) not between 2 and 200
    or char_length(coalesce(p_specifications,''))>5000
    or p_quantity is null or p_quantity not between 1 and 10000
    or p_starts_on is null or p_ends_on is null or p_ends_on<p_starts_on
    or p_starts_on<current_date
    or p_city is null or char_length(trim(p_city)) not between 2 and 100
    or char_length(coalesce(p_delivery_address,''))>700
    or p_urgency not in ('normal','urgent','production_stopped')
  then raise exception 'invalid rental request'; end if;

  insert into public.rental_requests(
    operation_id,company_id,created_by,item_category,item_name,specifications,quantity,
    starts_on,ends_on,city,delivery_address,urgency
  ) values(
    gen_random_uuid(),c,auth.uid(),trim(p_category),trim(p_item_name),nullif(trim(coalesce(p_specifications,'')),''),
    p_quantity,p_starts_on,p_ends_on,trim(p_city),nullif(trim(coalesce(p_delivery_address,'')),''),p_urgency
  ) returning id into r;

  perform public.match_rental_request_to_providers(r);
  return r;
end $$;

create or replace function public.submit_rental_offer(
  p_request uuid,p_daily_rate numeric,p_deposit numeric,p_delivery_fee numeric,
  p_delivery_hours integer,p_notes text
) returns uuid
language plpgsql security definer set search_path=public as $$
declare pid uuid; rid uuid; oid uuid;
begin
  pid:=public.provider_id_for_user();
  if pid is null or not public.provider_rental_enabled(pid) then raise exception 'rental capability required'; end if;
  if not exists(select 1 from public.rental_matches where request_id=p_request and provider_id=pid and status='matched')
    then raise exception 'request not matched'; end if;
  if not exists(select 1 from public.rental_requests where id=p_request and status in ('open','offered'))
    then raise exception 'request not open'; end if;
  if p_daily_rate is null or p_daily_rate<=0 or coalesce(p_deposit,0)<0 or coalesce(p_delivery_fee,0)<0
    or p_delivery_hours is null or p_delivery_hours not between 1 and 8760
    or char_length(coalesce(p_notes,''))>4000
  then raise exception 'invalid rental offer'; end if;

  insert into public.rental_offers(request_id,provider_id,daily_rate,deposit,delivery_fee,delivery_hours,notes)
  values(p_request,pid,p_daily_rate,coalesce(p_deposit,0),coalesce(p_delivery_fee,0),p_delivery_hours,nullif(trim(coalesce(p_notes,'')),''))
  on conflict(request_id,provider_id) do update
    set daily_rate=excluded.daily_rate,deposit=excluded.deposit,delivery_fee=excluded.delivery_fee,
        delivery_hours=excluded.delivery_hours,notes=excluded.notes,status='submitted',updated_at=clock_timestamp()
  returning id into oid;

  update public.rental_requests set status='offered' where id=p_request and status='open';
  return oid;
end $$;

create or replace function public.withdraw_rental_offer(p_offer uuid)
returns void language plpgsql security definer set search_path=public as $$
declare pid uuid; rid uuid;
begin
  pid:=public.provider_id_for_user();
  update public.rental_offers o set status='withdrawn',updated_at=clock_timestamp()
   where o.id=p_offer and o.provider_id=pid and o.status='submitted'
   and exists(select 1 from public.rental_requests r where r.id=o.request_id and r.status in ('open','offered'))
   returning request_id into rid;
  if rid is null then raise exception 'offer cannot be withdrawn'; end if;
end $$;

create or replace function public.accept_rental_offer(p_offer uuid)
returns void language plpgsql security definer set search_path=public as $$
declare o public.rental_offers; r public.rental_requests;
begin
  select * into o from public.rental_offers where id=p_offer for update;
  if o.id is null or o.status<>'submitted' then raise exception 'offer not available'; end if;
  select * into r from public.rental_requests where id=o.request_id for update;
  if r.id is null or r.status not in ('open','offered') or not public.is_company_member(r.company_id)
    then raise exception 'not authorized'; end if;

  update public.rental_offers set status=case when id=o.id then 'accepted' else 'rejected' end,updated_at=clock_timestamp()
    where request_id=r.id and status='submitted';
  update public.rental_requests set status='accepted',accepted_provider_id=o.provider_id where id=r.id;
end $$;

create or replace function public.cancel_rental_request(p_request uuid)
returns void language plpgsql security definer set search_path=public as $$
declare r public.rental_requests;
begin
  select * into r from public.rental_requests where id=p_request for update;
  if r.id is null or not public.is_company_member(r.company_id) or r.status not in ('open','offered')
    then raise exception 'request cannot be cancelled'; end if;
  update public.rental_requests set status='cancelled' where id=p_request;
  update public.rental_offers set status='rejected',updated_at=clock_timestamp()
   where request_id=p_request and status='submitted';
end $$;

create or replace function public.set_rental_status(p_request uuid,p_status text)
returns void language plpgsql security definer set search_path=public as $$
declare r public.rental_requests; pid uuid;
begin
  if p_status not in ('delivered','returned') then raise exception 'invalid status'; end if;
  select * into r from public.rental_requests where id=p_request for update;
  pid:=public.provider_id_for_user();
  if r.id is null or not (public.is_admin() or (pid is not null and r.accepted_provider_id=pid))
    then raise exception 'not authorized'; end if;
  if p_status='delivered' and r.status<>'accepted' then raise exception 'invalid transition'; end if;
  if p_status='returned' and r.status<>'delivered' then raise exception 'invalid transition'; end if;
  update public.rental_requests set status=p_status where id=p_request;
end $$;

create or replace function public.admin_set_provider_rental_enabled(p_provider uuid,p_enabled boolean)
returns void language plpgsql security definer set search_path=public as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_enabled then
    if not exists(select 1 from public.service_providers where id=p_provider and verification_status='verified')
      then raise exception 'provider must be verified'; end if;
    insert into public.provider_module_capabilities(provider_id,module_code,capability,verified)
    values(p_provider,'rental','rental',true)
    on conflict(provider_id,module_code,capability) do update set verified=true;
  else
    delete from public.provider_module_capabilities
    where provider_id=p_provider and module_code='rental' and capability='rental';
  end if;
end $$;

revoke execute on function public.sync_rental_operation() from public,anon,authenticated;
revoke execute on function public.provider_rental_enabled(uuid),public.owns_rental_request(uuid),public.can_view_rental_request(uuid) from public,anon;
grant execute on function public.provider_rental_enabled(uuid),public.owns_rental_request(uuid),public.can_view_rental_request(uuid) to authenticated;
revoke execute on function public.match_rental_request_to_providers(uuid) from public,anon;
grant execute on function public.match_rental_request_to_providers(uuid) to authenticated;
revoke execute on function public.create_rental_request(text,text,text,integer,date,date,text,text,text) from public,anon;
grant execute on function public.create_rental_request(text,text,text,integer,date,date,text,text,text) to authenticated;
revoke execute on function public.submit_rental_offer(uuid,numeric,numeric,numeric,integer,text) from public,anon;
grant execute on function public.submit_rental_offer(uuid,numeric,numeric,numeric,integer,text) to authenticated;
revoke execute on function public.withdraw_rental_offer(uuid),public.accept_rental_offer(uuid),public.cancel_rental_request(uuid),public.set_rental_status(uuid,text),public.admin_set_provider_rental_enabled(uuid,boolean) from public,anon;
grant execute on function public.withdraw_rental_offer(uuid),public.accept_rental_offer(uuid),public.cancel_rental_request(uuid),public.set_rental_status(uuid,text),public.admin_set_provider_rental_enabled(uuid,boolean) to authenticated;

commit;
