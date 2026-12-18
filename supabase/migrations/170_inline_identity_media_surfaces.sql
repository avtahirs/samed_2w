begin;

create or replace function public.public_content_author_media(p_posts uuid[])
returns table(post_id uuid,author_kind text,image_path text)
language sql stable security definer set search_path=public
as $$
  select p.id,p.author_kind,
    case when p.author_kind='company' then c.logo_path
         when p.author_kind='professional' then pr.profile_image_path
         else null end
  from public.content_posts p
  left join public.companies c on c.id=p.company_id and c.is_active
  left join public.profiles pr on pr.id=p.author_user_id and pr.is_active
  where p.status='published' and p.id=any(coalesce(p_posts,'{}'::uuid[]))
$$;

create or replace function public.public_trust_endorsement_media(p_target_type text,p_target uuid)
returns table(endorsement_id uuid,endorser_kind text,image_path text)
language sql stable security definer set search_path=public
as $$
  select e.id,
    case when e.endorser_company_id is not null then 'company' else 'user' end,
    case when e.endorser_company_id is not null then c.logo_path else p.profile_image_path end
  from public.trust_endorsements e
  left join public.companies c on c.id=e.endorser_company_id and c.is_active
  left join public.profiles p on p.id=e.endorser_user_id and p.is_active
  where e.status='active' and e.target_type=p_target_type
    and ((p_target_type='company' and e.target_company_id=p_target)
      or (p_target_type='professional' and e.target_user_id=p_target))
$$;

create or replace function public.public_identity_media_batch(
  p_user_ids uuid[] default '{}'::uuid[],
  p_company_ids uuid[] default '{}'::uuid[]
)
returns table(entity_type text,entity_id uuid,image_path text)
language sql stable security definer set search_path=public
as $$
  select 'user'::text,p.id,p.profile_image_path
  from public.profiles p
  where p.id=any(coalesce(p_user_ids,'{}'::uuid[]))
    and p.is_active and p.profile_image_path is not null
    and (p.id=auth.uid() or exists(select 1 from public.public_user_identity_profile(p.id)))
  union all
  select 'company'::text,c.id,c.logo_path
  from public.companies c
  where c.id=any(coalesce(p_company_ids,'{}'::uuid[]))
    and c.is_active and c.logo_path is not null
$$;

grant execute on function public.public_content_author_media(uuid[]) to anon,authenticated;
grant execute on function public.public_trust_endorsement_media(text,uuid) to anon,authenticated;
grant execute on function public.public_identity_media_batch(uuid[],uuid[]) to anon,authenticated;

commit;
