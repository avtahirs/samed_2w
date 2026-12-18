begin;

alter table public.profiles add column if not exists profile_image_path text;
alter table public.companies add column if not exists logo_path text;

alter table public.profiles drop constraint if exists profiles_profile_image_path_len;
alter table public.profiles add constraint profiles_profile_image_path_len
  check(profile_image_path is null or char_length(profile_image_path)<=700);

alter table public.companies drop constraint if exists companies_logo_path_len;
alter table public.companies add constraint companies_logo_path_len
  check(logo_path is null or char_length(logo_path)<=700);

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values(
  'profile-media','profile-media',true,5242880,
  array['image/jpeg','image/png','image/webp']::text[]
)
on conflict(id) do update
set public=true,
    file_size_limit=5242880,
    allowed_mime_types=array['image/jpeg','image/png','image/webp']::text[];

drop policy if exists profile_media_insert on storage.objects;
create policy profile_media_insert on storage.objects
for insert to authenticated
with check(
  bucket_id='profile-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
);

drop policy if exists profile_media_update on storage.objects;
create policy profile_media_update on storage.objects
for update to authenticated
using(
  bucket_id='profile-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
)
with check(
  bucket_id='profile-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
);

drop policy if exists profile_media_delete on storage.objects;
create policy profile_media_delete on storage.objects
for delete to authenticated
using(
  bucket_id='profile-media'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and owner_id=(select auth.uid())::text
);

create or replace function public.set_my_identity_image(p_path text,p_company uuid default null)
returns void
language plpgsql
security definer
set search_path=public,storage
as $function$
declare
  v_path text:=nullif(trim(coalesce(p_path,'')),'');
  v_company uuid;
begin
  if auth.uid() is null or not public.is_active_user() then
    raise exception 'active account required';
  end if;

  if v_path is not null then
    if split_part(v_path,'/',1)<>auth.uid()::text
       or v_path like '%..%'
       or not exists(
         select 1 from storage.objects o
         where o.bucket_id='profile-media'
           and o.name=v_path
           and o.owner_id=auth.uid()::text
       )
    then
      raise exception 'invalid profile media';
    end if;
  end if;

  if p_company is null then
    update public.profiles
    set profile_image_path=v_path,updated_at=clock_timestamp()
    where id=auth.uid() and is_active;
    if not found then raise exception 'active profile required'; end if;

    insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
    values(auth.uid(),
      case when v_path is null then 'profile_image_removed' else 'profile_image_changed' end,
      'profile',auth.uid(),
      jsonb_build_object('has_image',v_path is not null));
  else
    v_company:=public.current_company_id();
    if v_company is null or v_company<>p_company then raise exception 'active company required'; end if;

    if not public.current_company_has_permission('company.settings_manage')
       and not public.company_member_is_base_admin(v_company,auth.uid())
    then raise exception 'company settings permission required'; end if;

    update public.companies set logo_path=v_path where id=v_company and is_active;
    if not found then raise exception 'active company required'; end if;

    insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
    values(auth.uid(),
      case when v_path is null then 'company_logo_removed' else 'company_logo_changed' end,
      'company',v_company,
      jsonb_build_object('has_logo',v_path is not null));
  end if;
end
$function$;

create or replace function public.public_identity_media(p_target_type text,p_target uuid)
returns table(image_path text)
language sql
stable
security definer
set search_path=public
as $function$
  select p.profile_image_path
  from public.profiles p
  where p_target_type='user'
    and p.id=p_target
    and p.is_active
    and p.profile_image_path is not null
    and (
      p.id=auth.uid()
      or exists(select 1 from public.public_user_identity_profile(p.id))
    )
  union all
  select c.logo_path
  from public.companies c
  where p_target_type='company'
    and c.id=p_target
    and c.is_active
    and c.logo_path is not null
  limit 1
$function$;

grant execute on function public.set_my_identity_image(text,uuid) to authenticated;
grant execute on function public.public_identity_media(text,uuid) to anon,authenticated;
revoke execute on function public.set_my_identity_image(text,uuid) from public,anon;

comment on function public.set_my_identity_image(text,uuid) is
'Stores a verified profile photo for the signed-in user or a logo for the active company. Files must be owned by the acting user in profile-media.';
comment on function public.public_identity_media(text,uuid) is
'Returns public profile imagery while respecting personal account visibility.';

commit;
