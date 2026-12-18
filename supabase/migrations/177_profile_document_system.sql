begin;

create table if not exists public.profile_documents(
  id uuid primary key default gen_random_uuid(),
  owner_kind text not null check(owner_kind in ('person','company')),
  owner_user_id uuid references public.profiles(id) on delete cascade,
  owner_company_id uuid references public.companies(id) on delete cascade,
  document_type text not null,
  title text not null,
  issuer text,
  document_number text,
  issued_on date,
  expires_on date,
  storage_path text not null unique,
  original_filename text,
  mime_type text not null,
  show_on_profile boolean not null default false,
  verification_status text not null default 'unverified'
    check(verification_status in ('unverified','pending','verified','rejected','expired')),
  verification_note text,
  verified_by uuid references public.profiles(id),
  verified_at timestamptz,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint profile_document_exact_owner check(
    (owner_kind='person' and owner_user_id is not null and owner_company_id is null)
    or (owner_kind='company' and owner_company_id is not null and owner_user_id is null)
  ),
  constraint profile_document_title_len check(char_length(trim(title)) between 2 and 180),
  constraint profile_document_issuer_len check(issuer is null or char_length(issuer)<=180),
  constraint profile_document_number_len check(document_number is null or char_length(document_number)<=100),
  constraint profile_document_storage_path_len check(char_length(storage_path) between 10 and 500),
  constraint profile_document_dates check(expires_on is null or issued_on is null or expires_on>=issued_on)
);

create index if not exists profile_documents_person_idx
  on public.profile_documents(owner_user_id,created_at desc) where owner_kind='person';
create index if not exists profile_documents_company_idx
  on public.profile_documents(owner_company_id,created_at desc) where owner_kind='company';
create index if not exists profile_documents_public_idx
  on public.profile_documents(owner_kind,show_on_profile,verification_status,created_at desc);

alter table public.profile_documents enable row level security;
revoke all on public.profile_documents from anon,authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values(
  'profile-documents','profile-documents',false,15728640,
  array['application/pdf','image/jpeg','image/png','image/webp']::text[]
)
on conflict(id) do update set
  public=false,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

create or replace function public.can_manage_profile_document_owner(
  p_owner_kind text,p_owner_user uuid,p_owner_company uuid
) returns boolean
language sql stable security definer set search_path=public
as $$
  select case
    when p_owner_kind='person'
      then auth.uid() is not null and auth.uid()=p_owner_user and public.is_active_user()
    when p_owner_kind='company'
      then auth.uid() is not null and p_owner_company is not null and public.is_active_user()
       and public.company_user_has_permission(p_owner_company,auth.uid(),'company.settings_manage')
    else false
  end
$$;

create or replace function public.save_profile_document(
  p_owner_kind text,p_owner_company uuid,p_document_type text,p_title text,p_issuer text,
  p_document_number text,p_issued_on date,p_expires_on date,p_storage_path text,
  p_original_filename text,p_mime_type text,p_show_on_profile boolean
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare
  v_user uuid:=auth.uid();
  v_id uuid;
  v_owner_user uuid;
begin
  if v_user is null or not public.is_active_user() then raise exception 'active account required'; end if;
  v_owner_user:=case when p_owner_kind='person' then v_user else null end;

  if p_owner_kind not in ('person','company')
     or not public.can_manage_profile_document_owner(p_owner_kind,v_owner_user,p_owner_company)
  then raise exception 'not authorized'; end if;

  if p_document_type not in (
    'trade_registry','activity_certificate','signature_circular','tax_certificate','capacity_report',
    'company_license','company_certificate','diploma','graduation','mastership','journeyman',
    'vocational_qualification','professional_license','course','participation','certificate','other'
  ) then raise exception 'invalid document type'; end if;

  if char_length(trim(coalesce(p_title,''))) not between 2 and 180
     or char_length(coalesce(p_issuer,''))>180
     or char_length(coalesce(p_document_number,''))>100
     or char_length(coalesce(p_storage_path,'')) not between 10 and 500
     or p_mime_type not in ('application/pdf','image/jpeg','image/png','image/webp')
     or (p_expires_on is not null and p_issued_on is not null and p_expires_on<p_issued_on)
  then raise exception 'invalid document'; end if;

  if p_owner_kind='person' and p_storage_path not like v_user::text||'/person/%'
  then raise exception 'invalid storage path'; end if;
  if p_owner_kind='company' and p_storage_path not like v_user::text||'/company/'||p_owner_company::text||'/%'
  then raise exception 'invalid storage path'; end if;

  insert into public.profile_documents(
    owner_kind,owner_user_id,owner_company_id,document_type,title,issuer,document_number,
    issued_on,expires_on,storage_path,original_filename,mime_type,show_on_profile,
    verification_status,created_by
  ) values(
    p_owner_kind,v_owner_user,p_owner_company,p_document_type,trim(p_title),
    nullif(trim(coalesce(p_issuer,'')),''),
    nullif(trim(coalesce(p_document_number,'')),''),
    p_issued_on,p_expires_on,p_storage_path,nullif(trim(coalesce(p_original_filename,'')),''),
    p_mime_type,coalesce(p_show_on_profile,false),'unverified',v_user
  ) returning id into v_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(v_user,'profile_document_uploaded','profile_document',v_id,
    jsonb_build_object('owner_kind',p_owner_kind,'owner_company_id',p_owner_company,'document_type',p_document_type,'show_on_profile',coalesce(p_show_on_profile,false)));
  return v_id;
end $$;

create or replace function public.set_profile_document_visibility(p_document uuid,p_show boolean)
returns void
language plpgsql security definer set search_path=public
as $$
declare d public.profile_documents;
begin
  select * into d from public.profile_documents where id=p_document;
  if d.id is null or not public.can_manage_profile_document_owner(d.owner_kind,d.owner_user_id,d.owner_company_id)
  then raise exception 'not authorized'; end if;

  update public.profile_documents
  set show_on_profile=coalesce(p_show,false),updated_at=clock_timestamp()
  where id=p_document;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'profile_document_visibility_changed','profile_document',p_document,
    jsonb_build_object('show_on_profile',coalesce(p_show,false)));
end $$;

create or replace function public.delete_profile_document_record(p_document uuid)
returns text
language plpgsql security definer set search_path=public
as $$
declare d public.profile_documents;
begin
  select * into d from public.profile_documents where id=p_document;
  if d.id is null or not public.can_manage_profile_document_owner(d.owner_kind,d.owner_user_id,d.owner_company_id)
  then raise exception 'not authorized'; end if;

  delete from public.profile_documents where id=p_document;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'profile_document_deleted','profile_document',p_document,
    jsonb_build_object('owner_kind',d.owner_kind,'owner_company_id',d.owner_company_id,'document_type',d.document_type));
  return d.storage_path;
end $$;

create or replace function public.my_profile_documents(p_owner_kind text,p_company uuid default null)
returns table(
  id uuid,document_type text,title text,issuer text,document_number text,issued_on date,expires_on date,
  storage_path text,original_filename text,mime_type text,show_on_profile boolean,
  verification_status text,verification_note text,verified_at timestamptz,created_at timestamptz
)
language sql stable security definer set search_path=public
as $$
  select d.id,d.document_type,d.title,d.issuer,d.document_number,d.issued_on,d.expires_on,
    d.storage_path,d.original_filename,d.mime_type,d.show_on_profile,
    d.verification_status,d.verification_note,d.verified_at,d.created_at
  from public.profile_documents d
  where (
    p_owner_kind='person' and d.owner_kind='person' and d.owner_user_id=auth.uid()
  ) or (
    p_owner_kind='company' and d.owner_kind='company' and d.owner_company_id=p_company
    and (
      public.company_user_has_permission(p_company,auth.uid(),'company.settings_manage')
      or public.company_user_has_permission(p_company,auth.uid(),'compliance.view')
    )
  )
  order by d.created_at desc
$$;

create or replace function public.public_profile_documents(p_owner_kind text,p_owner uuid)
returns table(
  id uuid,document_type text,title text,issuer text,document_number text,issued_on date,expires_on date,
  storage_path text,original_filename text,mime_type text,verification_status text,verified_at timestamptz
)
language sql stable security definer set search_path=public
as $$
  select d.id,d.document_type,d.title,d.issuer,d.document_number,d.issued_on,d.expires_on,
    d.storage_path,d.original_filename,d.mime_type,d.verification_status,d.verified_at
  from public.profile_documents d
  where d.show_on_profile
    and (
      (p_owner_kind='person' and d.owner_kind='person' and d.owner_user_id=p_owner
        and exists(select 1 from public.profiles p where p.id=p_owner and p.is_active))
      or
      (p_owner_kind='company' and d.owner_kind='company' and d.owner_company_id=p_owner
        and exists(select 1 from public.companies c where c.id=p_owner and c.is_active))
    )
  order by coalesce(d.issued_on,d.created_at::date) desc,d.created_at desc
$$;

revoke execute on function public.can_manage_profile_document_owner(text,uuid,uuid) from public,anon,authenticated;
grant execute on function public.can_manage_profile_document_owner(text,uuid,uuid) to authenticated;
revoke execute on function public.save_profile_document(text,uuid,text,text,text,text,date,date,text,text,text,boolean) from public,anon,authenticated;
grant execute on function public.save_profile_document(text,uuid,text,text,text,text,date,date,text,text,text,boolean) to authenticated;
revoke execute on function public.set_profile_document_visibility(uuid,boolean) from public,anon,authenticated;
grant execute on function public.set_profile_document_visibility(uuid,boolean) to authenticated;
revoke execute on function public.delete_profile_document_record(uuid) from public,anon,authenticated;
grant execute on function public.delete_profile_document_record(uuid) to authenticated;
revoke execute on function public.my_profile_documents(text,uuid) from public,anon,authenticated;
grant execute on function public.my_profile_documents(text,uuid) to authenticated;
revoke execute on function public.public_profile_documents(text,uuid) from public;
grant execute on function public.public_profile_documents(text,uuid) to anon,authenticated;

drop policy if exists profile_documents_insert on storage.objects;
create policy profile_documents_insert on storage.objects
for insert to authenticated
with check(
  bucket_id='profile-documents'
  and owner_id=auth.uid()::text
  and (storage.foldername(name))[1]=auth.uid()::text
  and (
    (storage.foldername(name))[2]='person'
    or (
      (storage.foldername(name))[2]='company'
      and public.can_manage_profile_document_owner('company',null,((storage.foldername(name))[3])::uuid)
    )
  )
);

drop policy if exists profile_documents_owner_read on storage.objects;
create policy profile_documents_owner_read on storage.objects
for select to authenticated
using(
  bucket_id='profile-documents'
  and (
    owner_id=auth.uid()::text
    or exists(
      select 1 from public.profile_documents d
      where d.storage_path=storage.objects.name
        and (
          public.can_manage_profile_document_owner(d.owner_kind,d.owner_user_id,d.owner_company_id)
          or (
            d.owner_kind='company'
            and public.company_user_has_permission(d.owner_company_id,auth.uid(),'compliance.view')
          )
        )
    )
  )
);

drop policy if exists profile_documents_public_read on storage.objects;
create policy profile_documents_public_read on storage.objects
for select to anon,authenticated
using(
  bucket_id='profile-documents'
  and exists(
    select 1 from public.profile_documents d
    where d.storage_path=storage.objects.name and d.show_on_profile
  )
);

drop policy if exists profile_documents_delete on storage.objects;
create policy profile_documents_delete on storage.objects
for delete to authenticated
using(
  bucket_id='profile-documents'
  and not exists(select 1 from public.profile_documents d where d.storage_path=storage.objects.name)
  and (
    owner_id=auth.uid()::text
    or (
      (storage.foldername(name))[2]='company'
      and public.company_user_has_permission(((storage.foldername(name))[3])::uuid,auth.uid(),'company.settings_manage')
    )
  )
);

commit;
