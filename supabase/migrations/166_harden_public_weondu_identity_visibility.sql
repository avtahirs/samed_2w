begin;

create or replace function public.public_weondu_identity(p_target_type text,p_target uuid)
returns table(weondu_id text,weondu_handle text,display_label text)
language sql
stable
security definer
set search_path=public
as $function$
  select
    r.weondu_id,
    case when r.handle is null then null else 'W:'||lower(r.handle) end,
    r.display_label
  from public.weondu_identity_registry r
  where
    (
      p_target_type='user'
      and r.entity_type='user'
      and r.user_id=p_target
      and exists(
        select 1 from public.profiles p
        where p.id=p_target and p.is_active
          and (p.id=auth.uid() or public.trust_professional_visible(p.id))
      )
    )
    or
    (
      p_target_type='company'
      and r.entity_type='company'
      and r.company_id=p_target
      and exists(select 1 from public.companies c where c.id=p_target and c.is_active)
    )
  limit 1
$function$;

create or replace function public.resolve_weondu_identity(p_query text)
returns table(entity_type text,entity_id uuid,weondu_id text,weondu_handle text,display_label text)
language plpgsql
stable
security definer
set search_path=public
as $function$
declare
  v_raw text:=trim(coalesce(p_query,''));
  v_id text;
  v_handle text;
begin
  if v_raw ~* '^[KC][0-9]{8}$' then
    v_id:=upper(v_raw);
    return query
    select r.entity_type,coalesce(r.user_id,r.company_id),r.weondu_id,
           case when r.handle is null then null else 'W:'||lower(r.handle) end,r.display_label
    from public.weondu_identity_registry r
    where r.weondu_id=v_id
      and (
        (r.entity_type='company' and exists(select 1 from public.companies c where c.id=r.company_id and c.is_active))
        or
        (r.entity_type='user' and exists(
          select 1 from public.profiles p
          where p.id=r.user_id and p.is_active and public.trust_professional_visible(p.id)
        ))
      )
    limit 1;
    return;
  end if;

  v_handle:=public.normalize_weondu_handle(v_raw);
  if char_length(v_handle)<3 then return; end if;

  return query
  select r.entity_type,coalesce(r.user_id,r.company_id),r.weondu_id,
         'W:'||lower(r.handle),r.display_label
  from public.weondu_identity_registry r
  where lower(r.handle)=lower(v_handle)
    and (
      (r.entity_type='company' and exists(select 1 from public.companies c where c.id=r.company_id and c.is_active))
      or
      (r.entity_type='user' and exists(
        select 1 from public.profiles p
        where p.id=r.user_id and p.is_active and public.trust_professional_visible(p.id)
      ))
    )
  limit 1;
end
$function$;

comment on function public.public_weondu_identity(text,uuid) is
'Returns a public WEONDU identity for active companies and visible professional users; a signed-in user may always read their own identity.';
comment on function public.resolve_weondu_identity(text) is
'Resolves exact K/C IDs or case-insensitive W: short names, while respecting public professional visibility.';

commit;
