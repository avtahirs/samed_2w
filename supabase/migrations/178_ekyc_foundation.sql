begin;

create table if not exists public.ekyc_provider_settings(
  id smallint primary key default 1 check(id=1),
  provider_code text not null default 'none',
  provider_label text,
  enabled boolean not null default false,
  integration_ready boolean not null default false,
  environment text not null default 'sandbox' check(environment in ('sandbox','production')),
  require_nfc boolean not null default true,
  require_liveness boolean not null default true,
  require_face_match boolean not null default true,
  session_ttl_minutes integer not null default 30 check(session_ttl_minutes between 5 and 180),
  updated_at timestamptz not null default clock_timestamp(),
  updated_by uuid references public.profiles(id),
  constraint ekyc_provider_code_len check(char_length(provider_code) between 2 and 80),
  constraint ekyc_provider_label_len check(provider_label is null or char_length(provider_label)<=160)
);

insert into public.ekyc_provider_settings(id,provider_code,provider_label,enabled,integration_ready)
values(1,'none','Sağlayıcı henüz yapılandırılmadı',false,false)
on conflict(id) do nothing;

alter table public.ekyc_provider_settings enable row level security;
revoke all on public.ekyc_provider_settings from anon,authenticated;

create table if not exists public.ekyc_sessions(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  provider_code text not null,
  provider_session_id text,
  status text not null default 'created'
    check(status in ('created','redirect_ready','started','processing','verified','failed','expired','cancelled')),
  result_code text,
  nfc_passed boolean,
  liveness_passed boolean,
  face_match_passed boolean,
  document_authenticity_passed boolean,
  provider_reference text,
  launch_url text,
  expires_at timestamptz not null,
  completed_at timestamptz,
  failure_reason text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  constraint ekyc_provider_session_len check(provider_session_id is null or char_length(provider_session_id)<=300),
  constraint ekyc_result_code_len check(result_code is null or char_length(result_code)<=120),
  constraint ekyc_provider_reference_len check(provider_reference is null or char_length(provider_reference)<=500),
  constraint ekyc_launch_url_len check(launch_url is null or char_length(launch_url)<=2000),
  constraint ekyc_failure_reason_len check(failure_reason is null or char_length(failure_reason)<=1000)
);

create index if not exists ekyc_sessions_user_idx on public.ekyc_sessions(user_id,created_at desc);
create index if not exists ekyc_sessions_provider_session_idx on public.ekyc_sessions(provider_code,provider_session_id) where provider_session_id is not null;
create index if not exists ekyc_sessions_status_idx on public.ekyc_sessions(status,expires_at);

alter table public.ekyc_sessions enable row level security;
revoke all on public.ekyc_sessions from anon,authenticated;

create or replace function public.public_ekyc_settings()
returns table(
  enabled boolean,integration_ready boolean,provider_label text,environment text,
  require_nfc boolean,require_liveness boolean,require_face_match boolean
)
language sql stable security definer set search_path=public
as $$
  select s.enabled,s.integration_ready,s.provider_label,s.environment,
    s.require_nfc,s.require_liveness,s.require_face_match
  from public.ekyc_provider_settings s where s.id=1
$$;

create or replace function public.my_identity_verification_status()
returns table(
  status text,source_mode text,source_provider text,checked_at timestamptz,expires_at timestamptz,
  latest_ekyc_status text,latest_ekyc_id uuid,latest_ekyc_created_at timestamptz,
  ekyc_enabled boolean,ekyc_integration_ready boolean,ekyc_provider_label text
)
language plpgsql stable security definer set search_path=public
as $$
declare u uuid:=auth.uid();
begin
  if u is null or not public.is_active_user() then raise exception 'active account required'; end if;
  return query
  select i.status,i.source_mode,i.source_provider,i.checked_at,i.expires_at,
    e.status,e.id,e.created_at,s.enabled,s.integration_ready,s.provider_label
  from public.ekyc_provider_settings s
  left join lateral (
    select x.* from public.ekyc_sessions x where x.user_id=u order by x.created_at desc limit 1
  ) e on true
  left join public.user_identity_checks i on i.user_id=u
  where s.id=1;
end
$$;

create or replace function public.create_ekyc_session()
returns table(session_id uuid,provider_code text,status text,expires_at timestamptz)
language plpgsql security definer set search_path=public
as $
declare
  u uuid:=auth.uid(); s public.ekyc_provider_settings; existing public.ekyc_sessions;
  current_check public.user_identity_checks; new_id uuid; exp timestamptz;
begin
  if u is null or not public.is_active_user() then raise exception 'active account required'; end if;

  select * into current_check from public.user_identity_checks where user_id=u;
  if current_check.user_id is not null
     and current_check.status='clear'
     and (current_check.expires_at is null or current_check.expires_at>clock_timestamp())
  then raise exception 'identity already verified'; end if;

  select * into s from public.ekyc_provider_settings where id=1;
  if s.id is null or not s.enabled or not s.integration_ready or s.provider_code='none'
  then raise exception 'ekyc provider is not ready'; end if;

  select * into existing
  from public.ekyc_sessions x
  where x.user_id=u and x.status in ('created','redirect_ready','started','processing')
    and x.expires_at>clock_timestamp()
  order by x.created_at desc limit 1;

  if existing.id is not null then
    return query select existing.id,existing.provider_code,existing.status,existing.expires_at;
    return;
  end if;

  exp:=clock_timestamp()+make_interval(mins=>s.session_ttl_minutes);
  insert into public.ekyc_sessions(user_id,provider_code,status,expires_at)
  values(u,s.provider_code,'created',exp)
  returning id into new_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(u,'ekyc_session_created','ekyc_session',new_id,
    jsonb_build_object('provider_code',s.provider_code,'environment',s.environment));

  return query select new_id,s.provider_code,'created'::text,exp;
end
$;

create or replace function public.cancel_my_ekyc_session(p_session uuid)
returns void
language plpgsql security definer set search_path=public
as $$
begin
  update public.ekyc_sessions
  set status='cancelled',updated_at=clock_timestamp()
  where id=p_session and user_id=auth.uid()
    and status in ('created','redirect_ready','started','processing');
  if not found then raise exception 'session not cancellable'; end if;
end
$$;

create or replace function public.admin_ekyc_settings()
returns table(
  provider_code text,provider_label text,enabled boolean,integration_ready boolean,environment text,
  require_nfc boolean,require_liveness boolean,require_face_match boolean,
  session_ttl_minutes integer,updated_at timestamptz
)
language plpgsql stable security definer set search_path=public
as $$
begin
  if not public.platform_has_permission('compliance.view') then raise exception 'not authorized'; end if;
  return query
  select s.provider_code,s.provider_label,s.enabled,s.integration_ready,s.environment,
    s.require_nfc,s.require_liveness,s.require_face_match,s.session_ttl_minutes,s.updated_at
  from public.ekyc_provider_settings s where s.id=1;
end
$$;

create or replace function public.admin_update_ekyc_settings(
  p_provider_code text,p_provider_label text,p_enabled boolean,p_environment text,
  p_require_nfc boolean,p_require_liveness boolean,p_require_face_match boolean,p_session_ttl_minutes integer
) returns void
language plpgsql security definer set search_path=public
as $$
declare ready boolean;
begin
  if not public.platform_has_permission('compliance.manage') then raise exception 'not authorized'; end if;
  select integration_ready into ready from public.ekyc_provider_settings where id=1;

  if char_length(trim(coalesce(p_provider_code,''))) not between 2 and 80
     or char_length(coalesce(p_provider_label,''))>160
     or p_environment not in ('sandbox','production')
     or p_session_ttl_minutes not between 5 and 180
  then raise exception 'invalid ekyc settings'; end if;

  if coalesce(p_enabled,false) and (trim(p_provider_code)='none' or not coalesce(ready,false))
  then raise exception 'provider adapter and secrets are not ready'; end if;

  update public.ekyc_provider_settings
  set provider_code=trim(p_provider_code),
      provider_label=nullif(trim(coalesce(p_provider_label,'')),''),
      enabled=coalesce(p_enabled,false),
      environment=p_environment,
      require_nfc=coalesce(p_require_nfc,true),
      require_liveness=coalesce(p_require_liveness,true),
      require_face_match=coalesce(p_require_face_match,true),
      session_ttl_minutes=p_session_ttl_minutes,
      updated_at=clock_timestamp(),updated_by=auth.uid()
  where id=1;
end
$$;

create or replace function public.admin_ekyc_sessions(p_limit integer default 100)
returns table(
  id uuid,user_id uuid,user_name text,user_email text,provider_code text,provider_session_id text,status text,
  nfc_passed boolean,liveness_passed boolean,face_match_passed boolean,document_authenticity_passed boolean,
  result_code text,failure_reason text,created_at timestamptz,completed_at timestamptz
)
language plpgsql stable security definer set search_path=public
as $$
begin
  if not public.platform_has_permission('compliance.view') then raise exception 'not authorized'; end if;
  return query
  select e.id,e.user_id,p.full_name,au.email::text,e.provider_code,e.provider_session_id,e.status,
    e.nfc_passed,e.liveness_passed,e.face_match_passed,e.document_authenticity_passed,
    e.result_code,e.failure_reason,e.created_at,e.completed_at
  from public.ekyc_sessions e
  join public.profiles p on p.id=e.user_id
  left join auth.users au on au.id=e.user_id
  order by e.created_at desc
  limit least(greatest(coalesce(p_limit,100),1),500);
end
$$;

create or replace function public.server_mark_ekyc_integration_ready(
  p_provider_code text,p_provider_label text,p_ready boolean
) returns void
language plpgsql security definer set search_path=public
as $$
begin
  if char_length(trim(coalesce(p_provider_code,''))) not between 2 and 80
     or char_length(coalesce(p_provider_label,''))>160
  then raise exception 'invalid provider'; end if;

  update public.ekyc_provider_settings
  set provider_code=trim(p_provider_code),
      provider_label=nullif(trim(coalesce(p_provider_label,'')),''),
      integration_ready=coalesce(p_ready,false),
      enabled=case when coalesce(p_ready,false) then enabled else false end,
      updated_at=clock_timestamp()
  where id=1;
end
$$;

create or replace function public.apply_ekyc_result(
  p_session uuid,p_provider_session_id text,p_status text,p_result_code text,
  p_nfc_passed boolean,p_liveness_passed boolean,p_face_match_passed boolean,
  p_document_authenticity_passed boolean,p_provider_reference text,p_person_reference text,
  p_failure_reason text,p_metadata jsonb default '{}'::jsonb
) returns void
language plpgsql security definer set search_path=public
as $$
declare
  e public.ekyc_sessions; s public.ekyc_provider_settings; final_clear boolean:=false;
  summary text; h text;
begin
  select * into e from public.ekyc_sessions where id=p_session for update;
  if e.id is null then raise exception 'session not found'; end if;

  if e.status in ('verified','failed','expired','cancelled')
  then raise exception 'session already finalized'; end if;

  if e.expires_at<=clock_timestamp()
  then
    update public.ekyc_sessions
    set status='expired',updated_at=clock_timestamp()
    where id=e.id;
    raise exception 'session expired';
  end if;

  if e.provider_session_id is not null
     and nullif(trim(coalesce(p_provider_session_id,'')),'') is distinct from e.provider_session_id
  then raise exception 'provider session mismatch'; end if;

  select * into s from public.ekyc_provider_settings where id=1;

  if p_status not in ('verified','failed','processing')
     or char_length(coalesce(p_provider_session_id,''))>300
     or char_length(coalesce(p_result_code,''))>120
     or char_length(coalesce(p_provider_reference,''))>500
     or char_length(coalesce(p_person_reference,''))>500
     or char_length(coalesce(p_failure_reason,''))>1000
  then raise exception 'invalid ekyc result'; end if;

  final_clear:=p_status='verified'
    and (not s.require_nfc or p_nfc_passed is true)
    and (not s.require_liveness or p_liveness_passed is true)
    and (not s.require_face_match or p_face_match_passed is true)
    and p_document_authenticity_passed is true;

  update public.ekyc_sessions
  set provider_session_id=coalesce(provider_session_id,nullif(trim(coalesce(p_provider_session_id,'')),'')),
      status=case when final_clear then 'verified' when p_status='verified' then 'failed' else p_status end,
      result_code=nullif(trim(coalesce(p_result_code,'')),''),
      nfc_passed=p_nfc_passed,liveness_passed=p_liveness_passed,face_match_passed=p_face_match_passed,
      document_authenticity_passed=p_document_authenticity_passed,
      provider_reference=nullif(trim(coalesce(p_provider_reference,'')),''),
      failure_reason=case
        when p_status='verified' and not final_clear then 'WEONDU zorunlu doğrulama kontrollerinin tamamı geçmedi.'
        else nullif(trim(coalesce(p_failure_reason,'')),'')
      end,
      metadata=coalesce(p_metadata,'{}'::jsonb),
      completed_at=case when p_status in ('verified','failed') then clock_timestamp() else completed_at end,
      updated_at=clock_timestamp()
  where id=e.id;

  if p_status in ('verified','failed') then
    summary:=concat_ws(' · ',
      case when p_nfc_passed then 'NFC geçti' else 'NFC geçmedi' end,
      case when p_liveness_passed then 'Canlılık geçti' else 'Canlılık geçmedi' end,
      case when p_face_match_passed then 'Yüz eşleşti' else 'Yüz eşleşmedi' end,
      case when p_document_authenticity_passed then 'Belge özgünlük kontrolü geçti' else 'Belge özgünlük kontrolü geçmedi' end
    );

    insert into public.user_identity_checks(
      user_id,status,source_mode,source_provider,evidence_summary,source_reference,
      checked_at,expires_at,checked_by,updated_at
    ) values(
      e.user_id,case when final_clear then 'clear' else 'review' end,'licensed_api',
      coalesce(s.provider_label,s.provider_code),summary,
      nullif(trim(coalesce(p_provider_reference,'')),''),
      clock_timestamp(),case when final_clear then clock_timestamp()+interval '1 year' else null end,
      e.user_id,clock_timestamp()
    )
    on conflict(user_id) do update set
      status=excluded.status,source_mode=excluded.source_mode,source_provider=excluded.source_provider,
      evidence_summary=excluded.evidence_summary,source_reference=excluded.source_reference,
      checked_at=excluded.checked_at,expires_at=excluded.expires_at,
      checked_by=excluded.checked_by,updated_at=excluded.updated_at;

    if final_clear and char_length(trim(coalesce(p_person_reference,'')))>=12 then
      h:=encode(public.phase1_person_reference_digest(lower(trim(p_person_reference))),'hex');
      insert into public.verified_person_accounts(
        person_reference_hash,user_id,verified_by,account_kind,is_primary,link_status,link_method
      )
      values(
        h,e.user_id,e.user_id,(select p.account_kind from public.profiles p where p.id=e.user_id),
        false,'verified','licensed_api'
      )
      on conflict(user_id) do update
      set person_reference_hash=excluded.person_reference_hash,
          verified_by=excluded.verified_by,
          account_kind=excluded.account_kind,
          is_primary=false,link_status='verified',link_method='licensed_api';
    end if;

    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(
      e.user_id,'identity_check_updated','Kimlik doğrulama sonucu',
      case when final_clear
        then 'Kimliğiniz otomatik kimlik doğrulama ile doğrulandı.'
        else 'Kimlik doğrulama tamamlandı ancak ek inceleme gerekiyor.'
      end,'ekyc_session',e.id
    );
  end if;
end
$$;

revoke execute on function public.public_ekyc_settings() from public;
grant execute on function public.public_ekyc_settings() to anon,authenticated;
revoke execute on function public.my_identity_verification_status() from public,anon,authenticated;
grant execute on function public.my_identity_verification_status() to authenticated;
revoke execute on function public.create_ekyc_session() from public,anon,authenticated;
grant execute on function public.create_ekyc_session() to authenticated;
revoke execute on function public.cancel_my_ekyc_session(uuid) from public,anon,authenticated;
grant execute on function public.cancel_my_ekyc_session(uuid) to authenticated;
revoke execute on function public.admin_ekyc_settings() from public,anon,authenticated;
grant execute on function public.admin_ekyc_settings() to authenticated;
revoke execute on function public.admin_update_ekyc_settings(text,text,boolean,text,boolean,boolean,boolean,integer) from public,anon,authenticated;
grant execute on function public.admin_update_ekyc_settings(text,text,boolean,text,boolean,boolean,boolean,integer) to authenticated;
revoke execute on function public.admin_ekyc_sessions(integer) from public,anon,authenticated;
grant execute on function public.admin_ekyc_sessions(integer) to authenticated;
revoke execute on function public.server_mark_ekyc_integration_ready(text,text,boolean) from public,anon,authenticated;
revoke execute on function public.apply_ekyc_result(uuid,text,text,text,boolean,boolean,boolean,boolean,text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.server_mark_ekyc_integration_ready(text,text,boolean) to service_role;
grant execute on function public.apply_ekyc_result(uuid,text,text,text,boolean,boolean,boolean,boolean,text,text,text,jsonb) to service_role;

commit;
