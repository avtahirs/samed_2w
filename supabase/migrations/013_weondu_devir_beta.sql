-- WEONDU Devir beta — corporate asset transfer marketplace.
begin;

insert into public.weondu_modules(code,name,status,sort_order)
values('transfer','WEONDU Devir','beta',50)
on conflict(code) do update set name=excluded.name,status=excluded.status,sort_order=excluded.sort_order;

update public.provider_module_capabilities set module_code='transfer' where module_code='liquidation';
delete from public.weondu_modules where code='liquidation';

create table public.transfer_listings(
 id uuid primary key default gen_random_uuid(),
 operation_id uuid not null,
 module_code text not null default 'transfer' references public.weondu_modules(code),
 company_id uuid not null references public.companies(id),
 created_by uuid not null references public.profiles(id),
 category text not null check(category in ('machine','industrial_electronics','test_measurement','surplus_spare','lot_line')),
 title text not null, description text not null, brand text, model text, serial_number text,
 manufacture_year integer, operating_hours numeric(14,1),
 quantity numeric(14,3) not null default 1, unit text not null default 'adet',
 condition text not null check(condition in ('unused','working','tested','untested','faulty','incomplete','for_parts')),
 condition_notes text,
 sale_mode text not null check(sale_mode in ('fixed_price','offers','negotiation')),
 asking_price numeric(16,2), currency text not null default 'TRY' check(currency in ('TRY','USD','EUR')),
 city text not null, location_summary text, capacity text, power text, dimensions_weight text,
 dismantling_required boolean not null default false, loading_responsibility text,
 inspection_available boolean not null default true, available_from date,
 status text not null default 'pending' check(status in ('pending','published','offer_accepted','completed','withdrawn','rejected')),
 admin_review_note text, approved_by uuid references public.profiles(id), approved_at timestamptz, published_at timestamptz,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 constraint transfer_module_only check(module_code='transfer'),
 constraint transfer_title_len check(char_length(title) between 3 and 220),
 constraint transfer_description_len check(char_length(description) between 10 and 12000),
 constraint transfer_brand_len check(brand is null or char_length(brand)<=120),
 constraint transfer_model_len check(model is null or char_length(model)<=160),
 constraint transfer_serial_len check(serial_number is null or char_length(serial_number)<=180),
 constraint transfer_year_range check(manufacture_year is null or manufacture_year between 1950 and 2100),
 constraint transfer_hours_range check(operating_hours is null or operating_hours>=0),
 constraint transfer_quantity_positive check(quantity>0),
 constraint transfer_unit_len check(char_length(unit) between 1 and 40),
 constraint transfer_condition_notes_len check(condition_notes is null or char_length(condition_notes)<=3000),
 constraint transfer_price_valid check((sale_mode='fixed_price' and asking_price is not null and asking_price>0) or (sale_mode<>'fixed_price' and (asking_price is null or asking_price>0))),
 constraint transfer_city_len check(char_length(city) between 2 and 100),
 constraint transfer_location_summary_len check(location_summary is null or char_length(location_summary)<=200),
 constraint transfer_capacity_len check(capacity is null or char_length(capacity)<=300),
 constraint transfer_power_len check(power is null or char_length(power)<=200),
 constraint transfer_dimensions_len check(dimensions_weight is null or char_length(dimensions_weight)<=500),
 constraint transfer_loading_len check(loading_responsibility is null or char_length(loading_responsibility)<=300),
 constraint transfer_admin_note_len check(admin_review_note is null or char_length(admin_review_note)<=3000),
 constraint transfer_operation_identity check(operation_id=id),
 constraint transfer_operation_fk foreign key(operation_id,company_id,module_code)
   references public.core_operations(id,company_id,module_code)
);

create table public.transfer_listing_private(
 listing_id uuid primary key references public.transfer_listings(id) on delete cascade,
 exact_address text, contact_note text,
 constraint transfer_private_address_len check(exact_address is null or char_length(exact_address)<=700),
 constraint transfer_private_contact_len check(contact_note is null or char_length(contact_note)<=2000)
);

create table public.transfer_media(
 id uuid primary key default gen_random_uuid(),
 listing_id uuid not null references public.transfer_listings(id) on delete cascade,
 uploaded_by uuid not null references public.profiles(id),
 storage_path text not null unique,
 media_type text not null check(media_type in ('image','video','document')),
 sort_order integer not null default 0,
 created_at timestamptz not null default now()
);

create table public.transfer_offers(
 id uuid primary key default gen_random_uuid(),
 listing_id uuid not null references public.transfer_listings(id) on delete cascade,
 buyer_company_id uuid not null references public.companies(id),
 created_by uuid not null references public.profiles(id),
 kind text not null default 'offer' check(kind in ('offer','interest')),
 amount numeric(16,2), currency text not null default 'TRY' check(currency in ('TRY','USD','EUR')),
 note text, inspection_requested boolean not null default false,
 status text not null default 'submitted' check(status in ('submitted','accepted','rejected','withdrawn')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(listing_id,buyer_company_id),
 constraint transfer_offer_amount_valid check((kind='offer' and amount is not null and amount>0) or (kind='interest' and amount is null)),
 constraint transfer_offer_note_len check(note is null or char_length(note)<=4000)
);

create index transfer_listings_status_category_idx on public.transfer_listings(status,category,created_at desc);
create index transfer_listings_company_created_idx on public.transfer_listings(company_id,created_at desc);
create index transfer_listings_city_idx on public.transfer_listings(city,status);
create index transfer_media_listing_sort_idx on public.transfer_media(listing_id,sort_order,created_at);
create index transfer_offers_listing_status_idx on public.transfer_offers(listing_id,status,created_at);
create index transfer_offers_buyer_idx on public.transfer_offers(buyer_company_id,created_at desc);

alter table public.transfer_listings enable row level security;
alter table public.transfer_listing_private enable row level security;
alter table public.transfer_media enable row level security;
alter table public.transfer_offers enable row level security;

create function public.owns_transfer_listing(p_listing uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.transfer_listings l where l.id=p_listing and public.is_company_member(l.company_id))
$$;
create function public.transfer_accepted_buyer(p_listing uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.transfer_offers o where o.listing_id=p_listing and o.status='accepted' and public.is_company_member(o.buyer_company_id))
$$;
create function public.can_view_transfer_listing(p_listing uuid)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.transfer_listings l where l.id=p_listing and (
   public.is_admin() or public.is_company_member(l.company_id) or l.status='published'
   or (l.status in ('offer_accepted','completed') and public.transfer_accepted_buyer(l.id))
 ))
$$;

create policy transfer_listings_read on public.transfer_listings for select to authenticated
 using(public.is_active_user() and public.can_view_transfer_listing(id));
create policy transfer_private_read on public.transfer_listing_private for select to authenticated
 using(public.is_active_user() and (public.is_admin() or public.owns_transfer_listing(listing_id) or public.transfer_accepted_buyer(listing_id)));
create policy transfer_media_read on public.transfer_media for select to authenticated
 using(public.is_active_user() and public.can_view_transfer_listing(listing_id));
create policy transfer_media_insert on public.transfer_media for insert to authenticated with check(
 uploaded_by=auth.uid() and public.owns_transfer_listing(listing_id)
 and exists(select 1 from public.transfer_listings l where l.id=listing_id and l.status='pending')
 and public.storage_parent(storage_path)=listing_id
 and exists(select 1 from storage.objects o where o.bucket_id='transfer-media' and o.name=transfer_media.storage_path and o.owner_id=auth.uid()::text)
);
create policy transfer_offers_read on public.transfer_offers for select to authenticated using(
 public.is_active_user() and (public.is_admin() or public.owns_transfer_listing(listing_id) or public.is_company_member(buyer_company_id))
);

revoke all on public.transfer_listings,public.transfer_listing_private,public.transfer_media,public.transfer_offers from anon,authenticated;
grant select on public.transfer_listings,public.transfer_listing_private,public.transfer_media,public.transfer_offers to authenticated;
grant insert(listing_id,uploaded_by,storage_path,media_type,sort_order) on public.transfer_media to authenticated;

insert into storage.buckets(id,name,public) values('transfer-media','transfer-media',false);
update storage.buckets set public=false,file_size_limit=15728640,
 allowed_mime_types=array['image/jpeg','image/png','image/webp','application/pdf','video/mp4']
where id='transfer-media';

create policy transfer_media_storage_read on storage.objects for select to authenticated using(
 bucket_id='transfer-media' and public.is_active_user() and public.can_view_transfer_listing(public.storage_parent(name))
);
create policy transfer_media_storage_insert on storage.objects for insert to authenticated with check(
 bucket_id='transfer-media' and owner_id=auth.uid()::text
 and public.owns_transfer_listing(public.storage_parent(name))
 and exists(select 1 from public.transfer_listings l where l.id=public.storage_parent(name) and l.status='pending')
);
create policy transfer_media_storage_delete on storage.objects for delete to authenticated using(
 bucket_id='transfer-media' and owner_id=auth.uid()::text and public.is_active_user()
 and public.owns_transfer_listing(public.storage_parent(name))
 and exists(select 1 from public.transfer_listings l where l.id=public.storage_parent(name) and l.status='pending')
 and not exists(select 1 from public.transfer_media m where m.storage_path=objects.name)
);

create function public.sync_transfer_operation()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if tg_op='INSERT' then
   new.module_code:='transfer'; new.operation_id:=new.id;
   insert into public.core_operations(id,module_code,company_id,created_by,status,created_at)
   values(new.id,'transfer',new.company_id,new.created_by,new.status,new.created_at);
 else
   if new.company_id<>old.company_id or new.module_code<>old.module_code or new.created_by<>old.created_by or new.operation_id<>old.operation_id
   then raise exception 'operation identity is immutable'; end if;
   update public.core_operations set status=new.status,updated_at=clock_timestamp() where id=new.operation_id;
 end if;
 new.updated_at:=clock_timestamp();
 return new;
end $$;
create trigger sync_transfer_operation before insert or update on public.transfer_listings
for each row execute function public.sync_transfer_operation();

create function public.create_transfer_listing(
  p_category text,p_title text,p_description text,p_brand text,p_model text,p_serial text,
  p_year integer,p_operating_hours numeric,p_quantity numeric,p_unit text,p_condition text,
  p_condition_notes text,p_sale_mode text,p_asking_price numeric,p_currency text,p_city text,
  p_location_summary text,p_exact_address text,p_contact_note text,p_capacity text,p_power text,
  p_dimensions_weight text,p_dismantling_required boolean,p_loading_responsibility text,
  p_inspection_available boolean,p_available_from date
) returns uuid
language plpgsql security definer set search_path=public as $$
declare c uuid; l uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
    then raise exception 'not authorized'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;
  if p_category not in ('machine','industrial_electronics','test_measurement','surplus_spare','lot_line')
    or p_title is null or char_length(trim(p_title)) not between 3 and 220
    or p_description is null or char_length(trim(p_description)) not between 10 and 12000
    or p_condition not in ('unused','working','tested','untested','faulty','incomplete','for_parts')
    or p_sale_mode not in ('fixed_price','offers','negotiation')
    or p_currency not in ('TRY','USD','EUR')
    or (p_sale_mode='fixed_price' and (p_asking_price is null or p_asking_price<=0))
    or (p_asking_price is not null and p_asking_price<=0)
    or p_quantity is null or p_quantity<=0
    or p_unit is null or char_length(trim(p_unit)) not between 1 and 40
    or p_city is null or char_length(trim(p_city)) not between 2 and 100
    or (p_year is not null and p_year not between 1950 and 2100)
    or (p_operating_hours is not null and p_operating_hours<0)
  then raise exception 'invalid transfer listing'; end if;
  insert into public.transfer_listings(
    operation_id,company_id,created_by,category,title,description,brand,model,serial_number,
    manufacture_year,operating_hours,quantity,unit,condition,condition_notes,sale_mode,
    asking_price,currency,city,location_summary,capacity,power,dimensions_weight,
    dismantling_required,loading_responsibility,inspection_available,available_from
  ) values(
    gen_random_uuid(),c,auth.uid(),p_category,trim(p_title),trim(p_description),
    nullif(trim(coalesce(p_brand,'')),''),nullif(trim(coalesce(p_model,'')),''),nullif(trim(coalesce(p_serial,'')),''),
    p_year,p_operating_hours,p_quantity,trim(p_unit),p_condition,nullif(trim(coalesce(p_condition_notes,'')),''),
    p_sale_mode,p_asking_price,p_currency,trim(p_city),nullif(trim(coalesce(p_location_summary,'')),''),
    nullif(trim(coalesce(p_capacity,'')),''),nullif(trim(coalesce(p_power,'')),''),
    nullif(trim(coalesce(p_dimensions_weight,'')),''),coalesce(p_dismantling_required,false),
    nullif(trim(coalesce(p_loading_responsibility,'')),''),coalesce(p_inspection_available,true),p_available_from
  ) returning id into l;
  insert into public.transfer_listing_private(listing_id,exact_address,contact_note)
  values(l,nullif(trim(coalesce(p_exact_address,'')),''),nullif(trim(coalesce(p_contact_note,'')),''));
  return l;
end $$;

create function public.admin_review_transfer_listing(p_listing uuid,p_status text,p_note text)
returns void language plpgsql security definer set search_path=public as $$
declare l public.transfer_listings;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_status not in ('published','rejected') then raise exception 'invalid review status'; end if;
  select * into l from public.transfer_listings where id=p_listing for update;
  if l.id is null or l.status<>'pending' then raise exception 'listing not pending'; end if;
  update public.transfer_listings
  set status=p_status,admin_review_note=nullif(trim(coalesce(p_note,'')),''),
      approved_by=auth.uid(),approved_at=clock_timestamp(),
      published_at=case when p_status='published' then clock_timestamp() else null end
  where id=p_listing;
end $$;

create function public.withdraw_transfer_listing(p_listing uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  update public.transfer_listings set status='withdrawn'
  where id=p_listing and public.is_company_member(company_id) and status in ('pending','published');
  if not found then raise exception 'listing cannot be withdrawn'; end if;
  update public.transfer_offers set status='rejected',updated_at=clock_timestamp()
  where listing_id=p_listing and status='submitted';
end $$;

create function public.submit_transfer_offer(
  p_listing uuid,p_kind text,p_amount numeric,p_currency text,p_note text,p_inspection boolean
) returns uuid
language plpgsql security definer set search_path=public as $$
declare buyer uuid; seller uuid; oid uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
    then raise exception 'not authorized'; end if;
  select company_id into buyer from public.company_members where user_id=auth.uid() limit 1;
  if buyer is null then raise exception 'company required'; end if;
  select company_id into seller from public.transfer_listings where id=p_listing and status='published' for update;
  if seller is null then raise exception 'listing not available'; end if;
  if seller=buyer then raise exception 'seller cannot bid'; end if;
  if p_kind not in ('offer','interest') or p_currency not in ('TRY','USD','EUR')
    or (p_kind='offer' and (p_amount is null or p_amount<=0))
    or (p_kind='interest' and p_amount is not null)
    or char_length(coalesce(p_note,''))>4000 then raise exception 'invalid offer'; end if;
  insert into public.transfer_offers(listing_id,buyer_company_id,created_by,kind,amount,currency,note,inspection_requested)
  values(p_listing,buyer,auth.uid(),p_kind,p_amount,p_currency,nullif(trim(coalesce(p_note,'')),''),coalesce(p_inspection,false))
  on conflict(listing_id,buyer_company_id) do update
  set created_by=auth.uid(),kind=excluded.kind,amount=excluded.amount,currency=excluded.currency,
      note=excluded.note,inspection_requested=excluded.inspection_requested,status='submitted',updated_at=clock_timestamp()
  returning id into oid;
  return oid;
end $$;

create function public.withdraw_transfer_offer(p_offer uuid)
returns void language plpgsql security definer set search_path=public as $$
declare buyer uuid;
begin
  select company_id into buyer from public.company_members where user_id=auth.uid() limit 1;
  update public.transfer_offers o set status='withdrawn',updated_at=clock_timestamp()
  where o.id=p_offer and o.buyer_company_id=buyer and o.status='submitted'
    and exists(select 1 from public.transfer_listings l where l.id=o.listing_id and l.status='published');
  if not found then raise exception 'offer cannot be withdrawn'; end if;
end $$;

create function public.accept_transfer_offer(p_offer uuid)
returns void language plpgsql security definer set search_path=public as $$
declare o public.transfer_offers; l public.transfer_listings;
begin
  select * into o from public.transfer_offers where id=p_offer for update;
  if o.id is null or o.status<>'submitted' then raise exception 'offer not available'; end if;
  select * into l from public.transfer_listings where id=o.listing_id for update;
  if l.id is null or l.status<>'published' or not public.is_company_member(l.company_id) then raise exception 'not authorized'; end if;
  update public.transfer_offers set status=case when id=o.id then 'accepted' else 'rejected' end,updated_at=clock_timestamp()
  where listing_id=l.id and status='submitted';
  update public.transfer_listings set status='offer_accepted' where id=l.id;
end $$;

create function public.complete_transfer_listing(p_listing uuid)
returns void language plpgsql security definer set search_path=public as $$
begin
  update public.transfer_listings set status='completed'
  where id=p_listing and status='offer_accepted' and (public.is_admin() or public.is_company_member(company_id));
  if not found then raise exception 'listing cannot be completed'; end if;
end $$;

revoke execute on function public.sync_transfer_operation() from public,anon,authenticated;
revoke execute on function public.owns_transfer_listing(uuid),public.transfer_accepted_buyer(uuid),public.can_view_transfer_listing(uuid) from public,anon;
grant execute on function public.owns_transfer_listing(uuid),public.transfer_accepted_buyer(uuid),public.can_view_transfer_listing(uuid) to authenticated;

revoke execute on function public.create_transfer_listing(text,text,text,text,text,text,integer,numeric,numeric,text,text,text,text,numeric,text,text,text,text,text,text,text,text,boolean,text,boolean,date) from public,anon;
grant execute on function public.create_transfer_listing(text,text,text,text,text,text,integer,numeric,numeric,text,text,text,text,numeric,text,text,text,text,text,text,text,text,boolean,text,boolean,date) to authenticated;
revoke execute on function public.admin_review_transfer_listing(uuid,text,text),public.withdraw_transfer_listing(uuid),public.submit_transfer_offer(uuid,text,numeric,text,text,boolean),public.withdraw_transfer_offer(uuid),public.accept_transfer_offer(uuid),public.complete_transfer_listing(uuid) from public,anon;
grant execute on function public.admin_review_transfer_listing(uuid,text,text),public.withdraw_transfer_listing(uuid),public.submit_transfer_offer(uuid,text,numeric,text,text,boolean),public.withdraw_transfer_offer(uuid),public.accept_transfer_offer(uuid),public.complete_transfer_listing(uuid) to authenticated;

commit;
