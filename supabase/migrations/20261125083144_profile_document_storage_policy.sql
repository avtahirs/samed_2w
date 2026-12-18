begin;

-- Keep profile_documents private. Storage RLS needs only the authorization
-- result, not client access to the document records.
create schema if not exists weondu_profile_document_policy;
revoke all on schema weondu_profile_document_policy from public, anon, authenticated;

create or replace function weondu_profile_document_policy.can_read_as_member(p_path text)
returns boolean
language sql stable security definer set search_path=pg_catalog,pg_temp
as $$
  select auth.uid() is not null and exists(
    select 1 from public.profile_documents d
    where d.storage_path=p_path
      and (
        public.can_manage_profile_document_owner(d.owner_kind,d.owner_user_id,d.owner_company_id)
        or (
          d.owner_kind='company'
          and public.company_user_has_permission(d.owner_company_id,auth.uid(),'compliance.view')
        )
      )
  )
$$;

create or replace function weondu_profile_document_policy.is_public(p_path text)
returns boolean
language sql stable security definer set search_path=pg_catalog,pg_temp
as $$
  select exists(
    select 1 from public.profile_documents d
    where d.storage_path=p_path and d.show_on_profile
  )
$$;

create or replace function weondu_profile_document_policy.can_delete_object(p_path text,p_owner_id text)
returns boolean
language sql stable security definer set search_path=pg_catalog,pg_temp
as $$
  select auth.uid() is not null
    and case
      when p_owner_id=auth.uid()::text then true
      when parts.folders[2]='company'
        and parts.folders[3] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then public.company_user_has_permission(parts.folders[3]::uuid,auth.uid(),'company.settings_manage')
      else false
    end
    and not exists(select 1 from public.profile_documents d where d.storage_path=p_path)
  from (select storage.foldername(p_path) as folders) parts
$$;

revoke all on function weondu_profile_document_policy.can_read_as_member(text) from public,anon,authenticated;
revoke all on function weondu_profile_document_policy.is_public(text) from public,anon,authenticated;
revoke all on function weondu_profile_document_policy.can_delete_object(text,text) from public,anon,authenticated;
grant execute on function weondu_profile_document_policy.can_read_as_member(text) to authenticated;
grant execute on function weondu_profile_document_policy.is_public(text) to anon,authenticated;
grant execute on function weondu_profile_document_policy.can_delete_object(text,text) to authenticated;

alter policy profile_documents_owner_read on storage.objects using (
  case when bucket_id='profile-documents' then
    owner_id=auth.uid()::text or weondu_profile_document_policy.can_read_as_member(name)
  else false end
);

alter policy profile_documents_public_read on storage.objects using (
  case when bucket_id='profile-documents' then weondu_profile_document_policy.is_public(name)
  else false end
);

alter policy profile_documents_delete on storage.objects using (
  case when bucket_id='profile-documents' then weondu_profile_document_policy.can_delete_object(name,owner_id)
  else false end
);

commit;
