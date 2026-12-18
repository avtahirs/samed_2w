begin;

-- WEONDU Faz 1 — Ticari Gayrimenkul Zorunlu Kimlik / Yetki Kapısı
-- Hassas kimlik verisi tutulmaz; yalnız doğrulama sonucu, kaynak ve geçerlilik kaydı saklanır.

create table if not exists public.user_identity_checks(
  user_id uuid primary key references public.profiles(id) on delete cascade,
  status text not null default 'review' check(status in ('clear','review','blocked','expired')),
  source_mode text not null check(source_mode in ('manual','internal','licensed_api','partner')),
  source_provider text not null,
  evidence_summary text,
  source_reference text,
  checked_at timestamptz not null default now(),
  expires_at timestamptz,
  checked_by uuid not null references public.profiles(id),
  updated_at timestamptz not null default now(),
  constraint user_identity_provider_len check(char_length(source_provider) between 2 and 120),
  constraint user_identity_evidence_len check(evidence_summary is null or char_length(evidence_summary)<=2000),
  constraint user_identity_reference_len check(source_reference is null or char_length(source_reference)<=500),
  constraint user_identity_expiry check(expires_at is null or expires_at>checked_at)
);

create table if not exists public.company_member_authority_checks(
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  authority_type text not null check(authority_type in ('property_represent','property_sign')),
  status text not null default 'review' check(status in ('clear','review','blocked','expired')),
  source_mode text not null check(source_mode in ('manual','internal','public_registry','licensed_api','partner')),
  source_provider text not null,
  evidence_summary text,
  source_reference text,
  checked_at timestamptz not null default now(),
  expires_at timestamptz,
  checked_by uuid not null references public.profiles(id),
  updated_at timestamptz not null default now(),
  primary key(company_id,user_id,authority_type),
  foreign key(company_id,user_id) references public.company_members(company_id,user_id) on delete cascade,
  constraint company_member_authority_provider_len check(char_length(source_provider) between 2 and 120),
  constraint company_member_authority_evidence_len check(evidence_summary is null or char_length(evidence_summary)<=2500),
  constraint company_member_authority_reference_len check(source_reference is null or char_length(source_reference)<=500),
  constraint company_member_authority_expiry check(expires_at is null or expires_at>checked_at)
);

create index if not exists company_member_authority_user_idx
  on public.company_member_authority_checks(user_id,company_id,status);
create index if not exists company_member_authority_expiry_idx
  on public.company_member_authority_checks(expires_at);

alter table public.user_identity_checks enable row level security;
alter table public.company_member_authority_checks enable row level security;

revoke all on public.user_identity_checks,public.company_member_authority_checks from anon,authenticated;
grant select on public.user_identity_checks,public.company_member_authority_checks to authenticated;

drop policy if exists user_identity_checks_read on public.user_identity_checks;
create policy user_identity_checks_read on public.user_identity_checks
for select to authenticated using(
  public.is_admin() or user_id=auth.uid()
);

drop policy if exists company_member_authority_checks_read on public.company_member_authority_checks;
create policy company_member_authority_checks_read on public.company_member_authority_checks
for select to authenticated using(
  public.is_admin()
  or user_id=auth.uid()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('compliance.view')
  )
);

create or replace function public.user_identity_status(p_user uuid)
returns text
language sql stable security definer
set search_path=public
as $$
  select coalesce((
    select case
      when x.expires_at is not null and x.expires_at<=clock_timestamp() then 'expired'
      else x.status
    end
    from public.user_identity_checks x
    where x.user_id=p_user
  ),'missing')
$$;

create or replace function public.company_member_authority_status(
  p_company uuid,p_user uuid,p_authority_type text
) returns text
language sql stable security definer
set search_path=public
as $$
  select coalesce((
    select case
      when x.expires_at is not null and x.expires_at<=clock_timestamp() then 'expired'
      else x.status
    end
    from public.company_member_authority_checks x
    where x.company_id=p_company
      and x.user_id=p_user
      and x.authority_type=p_authority_type
  ),'missing')
$$;

create or replace function public.property_trade_gate_snapshot(p_action text default 'publish')
returns table(
  action_code text,
  company_id uuid,
  user_id uuid,
  identity_status text,
  membership_ok boolean,
  kyb_status text,
  company_signatory_status text,
  representation_status text,
  signature_status text,
  allowed boolean,
  blockers text[]
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  c uuid;
  u uuid;
  identity_value text;
  kyb_value text;
  company_signatory_value text;
  represent_value text;
  sign_value text;
  member_ok boolean;
  issues text[]:='{}'::text[];
begin
  if p_action not in ('publish','respond','accept','connect')
  then raise exception 'invalid property gate action'; end if;

  u:=auth.uid();
  c:=public.current_company_id();

  member_ok:=u is not null and c is not null and exists(
    select 1
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id and p.is_active
    where cm.company_id=c and cm.user_id=u
  );

  identity_value:=case when u is null then 'missing' else public.user_identity_status(u) end;
  kyb_value:=case when c is null then 'missing' else public.company_compliance_status(c,'kyb_registration') end;
  company_signatory_value:=case when c is null then 'missing' else public.company_compliance_status(c,'signatory_authority') end;
  represent_value:=case when c is null or u is null then 'missing'
    else public.company_member_authority_status(c,u,'property_represent') end;
  sign_value:=case when c is null or u is null then 'missing'
    else public.company_member_authority_status(c,u,'property_sign') end;

  if identity_value<>'clear' then issues:=array_append(issues,'Kimlik doğrulaması tamamlanmalı'); end if;
  if not member_ok then issues:=array_append(issues,'Aktif şirket üyeliği gerekli'); end if;
  if kyb_value<>'clear' then issues:=array_append(issues,'Şirket / KYB kaydı doğrulanmalı'); end if;
  if company_signatory_value<>'clear' then issues:=array_append(issues,'Şirket temsil / imza yapısı doğrulanmalı'); end if;
  if represent_value<>'clear' then issues:=array_append(issues,'Bu kullanıcı için ticari gayrimenkul temsil yetkisi doğrulanmalı'); end if;
  if p_action='accept' and sign_value<>'clear'
  then issues:=array_append(issues,'Bu kullanıcı için ticari gayrimenkul imza yetkisi doğrulanmalı'); end if;

  return query select
    p_action,c,u,identity_value,member_ok,kyb_value,company_signatory_value,
    represent_value,sign_value,cardinality(issues)=0,issues;
end $$;

create or replace function public.assert_property_trade_gate(p_action text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare s record;
begin
  select * into s from public.property_trade_gate_snapshot(p_action);
  if s.allowed is not true then
    raise exception 'commercial property verification gate required: %',
      array_to_string(coalesce(s.blockers,'{}'::text[]),' | ');
  end if;
end $$;

create or replace function public.admin_upsert_user_identity_check(
  p_user uuid,p_status text,p_source_mode text,p_source_provider text,
  p_evidence_summary text,p_source_reference text,p_checked_at timestamptz,p_expires_at timestamptz
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare v uuid;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active)
     or p_status not in ('clear','review','blocked','expired')
     or p_source_mode not in ('manual','internal','licensed_api','partner')
     or char_length(trim(coalesce(p_source_provider,''))) not between 2 and 120
     or char_length(coalesce(p_evidence_summary,''))>2000
     or char_length(coalesce(p_source_reference,''))>500
     or (p_expires_at is not null and p_expires_at<=coalesce(p_checked_at,clock_timestamp()))
  then raise exception 'invalid identity verification'; end if;

  insert into public.user_identity_checks(
    user_id,status,source_mode,source_provider,evidence_summary,source_reference,
    checked_at,expires_at,checked_by,updated_at
  ) values(
    p_user,p_status,p_source_mode,trim(p_source_provider),
    nullif(trim(coalesce(p_evidence_summary,'')),''),
    nullif(trim(coalesce(p_source_reference,'')),''),
    coalesce(p_checked_at,clock_timestamp()),p_expires_at,auth.uid(),clock_timestamp()
  )
  on conflict(user_id) do update set
    status=excluded.status,source_mode=excluded.source_mode,source_provider=excluded.source_provider,
    evidence_summary=excluded.evidence_summary,source_reference=excluded.source_reference,
    checked_at=excluded.checked_at,expires_at=excluded.expires_at,
    checked_by=auth.uid(),updated_at=clock_timestamp()
  returning user_id into v;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    p_user,'identity_check_updated','Kimlik doğrulama durumu güncellendi',
    case p_status
      when 'clear' then 'Kimlik doğrulamanız uygun olarak kaydedildi.'
      when 'blocked' then 'Kimlik doğrulamanız işlem kısıtı gerektiriyor.'
      when 'expired' then 'Kimlik doğrulamanızın geçerlilik süresi sona erdi.'
      else 'Kimlik doğrulamanız inceleme durumunda.'
    end,
    'user_identity_check',p_user
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'user_identity_check_upserted','user_identity_check',p_user,
    jsonb_build_object('status',p_status,'source_mode',p_source_mode,'source_provider',p_source_provider));

  return v;
end $$;

create or replace function public.admin_upsert_company_member_authority(
  p_company uuid,p_user uuid,p_authority_type text,p_status text,p_source_mode text,
  p_source_provider text,p_evidence_summary text,p_source_reference text,
  p_checked_at timestamptz,p_expires_at timestamptz
) returns text
language plpgsql security definer
set search_path=public
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if not exists(
       select 1 from public.company_members cm
       join public.profiles p on p.id=cm.user_id and p.is_active
       where cm.company_id=p_company and cm.user_id=p_user
     )
     or p_authority_type not in ('property_represent','property_sign')
     or p_status not in ('clear','review','blocked','expired')
     or p_source_mode not in ('manual','internal','public_registry','licensed_api','partner')
     or char_length(trim(coalesce(p_source_provider,''))) not between 2 and 120
     or char_length(coalesce(p_evidence_summary,''))>2500
     or char_length(coalesce(p_source_reference,''))>500
     or (p_expires_at is not null and p_expires_at<=coalesce(p_checked_at,clock_timestamp()))
  then raise exception 'invalid company member authority verification'; end if;

  insert into public.company_member_authority_checks(
    company_id,user_id,authority_type,status,source_mode,source_provider,
    evidence_summary,source_reference,checked_at,expires_at,checked_by,updated_at
  ) values(
    p_company,p_user,p_authority_type,p_status,p_source_mode,trim(p_source_provider),
    nullif(trim(coalesce(p_evidence_summary,'')),''),
    nullif(trim(coalesce(p_source_reference,'')),''),
    coalesce(p_checked_at,clock_timestamp()),p_expires_at,auth.uid(),clock_timestamp()
  )
  on conflict(company_id,user_id,authority_type) do update set
    status=excluded.status,source_mode=excluded.source_mode,source_provider=excluded.source_provider,
    evidence_summary=excluded.evidence_summary,source_reference=excluded.source_reference,
    checked_at=excluded.checked_at,expires_at=excluded.expires_at,
    checked_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    p_user,'company_authority_updated','Şirket temsil yetkiniz güncellendi',
    case
      when p_authority_type='property_sign' and p_status='clear'
        then 'Ticari gayrimenkul imza yetkiniz doğrulandı.'
      when p_authority_type='property_represent' and p_status='clear'
        then 'Ticari gayrimenkul temsil yetkiniz doğrulandı.'
      else 'Ticari gayrimenkul yetki kaydınız güncellendi.'
    end,
    'company',p_company
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_member_authority_upserted','company',p_company,
    jsonb_build_object('user_id',p_user,'authority_type',p_authority_type,'status',p_status));

  return p_authority_type;
end $$;

create or replace function public.enforce_property_market_post_gate()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null and new.presentation_type='property' then
    if tg_op='INSERT' then
      perform public.assert_property_trade_gate('publish');
    elsif old.presentation_type is distinct from new.presentation_type then
      perform public.assert_property_trade_gate('publish');
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_property_market_post_gate on public.market_posts;
create trigger trg_property_market_post_gate
before insert or update of presentation_type on public.market_posts
for each row execute function public.enforce_property_market_post_gate();

create or replace function public.enforce_property_market_response_gate()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare property_post boolean;
begin
  select p.presentation_type='property' into property_post
  from public.market_posts p where p.id=new.post_id;

  if coalesce(property_post,false)
     and auth.uid() is not null
     and new.created_by=auth.uid()
  then
    if tg_op='INSERT' then
      perform public.assert_property_trade_gate('respond');
    elsif new.status='submitted'
      and (
        old.response_kind is distinct from new.response_kind
        or old.amount is distinct from new.amount
        or old.currency is distinct from new.currency
        or old.lead_time_days is distinct from new.lead_time_days
        or old.note is distinct from new.note
        or old.status is distinct from new.status
      )
    then
      perform public.assert_property_trade_gate('respond');
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_property_market_response_gate on public.market_responses;
create trigger trg_property_market_response_gate
before insert or update on public.market_responses
for each row execute function public.enforce_property_market_response_gate();

create or replace function public.enforce_property_acceptance_gate()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare property_post boolean;
begin
  select p.presentation_type='property' into property_post
  from public.market_posts p where p.id=new.post_id;

  if coalesce(property_post,false) and auth.uid() is not null then
    perform public.assert_property_trade_gate('accept');
  end if;
  return new;
end $$;

drop trigger if exists trg_property_acceptance_gate on public.market_accepted_terms;
create trigger trg_property_acceptance_gate
before insert on public.market_accepted_terms
for each row execute function public.enforce_property_acceptance_gate();

create or replace function public.enforce_property_connect_gate()
returns trigger
language plpgsql security definer
set search_path=public
as $$
declare property_context boolean;
begin
  if new.context_type='market_response' and new.market_response_id is not null then
    select p.presentation_type='property' into property_context
    from public.market_responses r
    join public.market_posts p on p.id=r.post_id
    where r.id=new.market_response_id;

    if coalesce(property_context,false) and auth.uid() is not null then
      perform public.assert_property_trade_gate('connect');
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_property_connect_gate on public.connect_sessions;
create trigger trg_property_connect_gate
before insert on public.connect_sessions
for each row execute function public.enforce_property_connect_gate();

revoke execute on function
  public.user_identity_status(uuid),
  public.company_member_authority_status(uuid,uuid,text),
  public.assert_property_trade_gate(text),
  public.enforce_property_market_post_gate(),
  public.enforce_property_market_response_gate(),
  public.enforce_property_acceptance_gate(),
  public.enforce_property_connect_gate()
from public,anon,authenticated;

revoke execute on function
  public.property_trade_gate_snapshot(text)
from public,anon;
grant execute on function public.property_trade_gate_snapshot(text) to authenticated;

revoke execute on function
  public.admin_upsert_user_identity_check(uuid,text,text,text,text,text,timestamptz,timestamptz),
  public.admin_upsert_company_member_authority(uuid,uuid,text,text,text,text,text,text,timestamptz,timestamptz)
from public,anon,authenticated;
grant execute on function
  public.admin_upsert_user_identity_check(uuid,text,text,text,text,text,timestamptz,timestamptz),
  public.admin_upsert_company_member_authority(uuid,uuid,text,text,text,text,text,text,timestamptz,timestamptz)
to authenticated;

commit;
