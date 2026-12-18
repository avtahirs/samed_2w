begin;

create or replace function public.public_user_identity_profile(p_user uuid)
returns table(
  user_id uuid,
  display_name text,
  account_kind text,
  identity_mode text,
  joined_at timestamptz,
  professional_profile_visible boolean
)
language sql
stable
security definer
set search_path=public
as $function$
  select
    p.id,
    case
      when p.public_identity_mode='full' then coalesce(p.full_name,'WEONDU kullanıcısı')
      when p.public_identity_mode='alias' then 'WEONDU kullanıcısı'
      else null
    end::text,
    p.account_kind,
    p.public_identity_mode,
    p.created_at,
    public.trust_professional_visible(p.id)
  from public.profiles p
  where p.id=p_user
    and p.is_active
    and p.public_identity_mode in ('full','alias')
  limit 1
$function$;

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
    case
      when p_target_type='user' then
        coalesce(
          (select u.display_name from public.public_user_identity_profile(p_target) u limit 1),
          case when r.user_id=auth.uid() then r.display_label else null end
        )
      else r.display_label
    end
  from public.weondu_identity_registry r
  where
    (
      p_target_type='user'
      and r.entity_type='user'
      and r.user_id=p_target
      and (
        r.user_id=auth.uid()
        or exists(select 1 from public.public_user_identity_profile(p_target))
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
    select
      r.entity_type,
      coalesce(r.user_id,r.company_id),
      r.weondu_id,
      case when r.handle is null then null else 'W:'||lower(r.handle) end,
      case
        when r.entity_type='user' then
          (select u.display_name from public.public_user_identity_profile(r.user_id) u limit 1)
        else r.display_label
      end
    from public.weondu_identity_registry r
    where r.weondu_id=v_id
      and (
        (r.entity_type='company' and exists(select 1 from public.companies c where c.id=r.company_id and c.is_active))
        or
        (r.entity_type='user' and exists(select 1 from public.public_user_identity_profile(r.user_id)))
      )
    limit 1;
    return;
  end if;

  v_handle:=public.normalize_weondu_handle(v_raw);
  if char_length(v_handle)<3 then return; end if;

  return query
  select
    r.entity_type,
    coalesce(r.user_id,r.company_id),
    r.weondu_id,
    'W:'||lower(r.handle),
    case
      when r.entity_type='user' then
        (select u.display_name from public.public_user_identity_profile(r.user_id) u limit 1)
      else r.display_label
    end
  from public.weondu_identity_registry r
  where lower(r.handle)=lower(v_handle)
    and (
      (r.entity_type='company' and exists(select 1 from public.companies c where c.id=r.company_id and c.is_active))
      or
      (r.entity_type='user' and exists(select 1 from public.public_user_identity_profile(r.user_id)))
    )
  limit 1;
end
$function$;

grant execute on function public.public_user_identity_profile(uuid) to anon,authenticated;

comment on function public.public_user_identity_profile(uuid) is
'Minimal public account identity. Private accounts are omitted; alias mode never exposes the stored full name.';

commit;
