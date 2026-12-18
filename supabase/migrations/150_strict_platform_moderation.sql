begin;

create table if not exists public.moderation_settings(
  id smallint primary key default 1 check(id=1),
  mode text not null default 'strict' check(mode in ('strict','standard')),
  repeat_window_days integer not null default 30 check(repeat_window_days between 1 and 365),
  restrict_after_count integer not null default 3 check(restrict_after_count between 1 and 20),
  restrict_hours integer not null default 24 check(restrict_hours between 1 and 720),
  severe_restrict_hours integer not null default 72 check(severe_restrict_hours between 1 and 2160),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id)
);
insert into public.moderation_settings(id) values(1) on conflict(id) do nothing;

create table if not exists public.moderation_rules(
  id uuid primary key default gen_random_uuid(),
  category text not null check(category in ('profanity','insult','threat','violence','hate','sexual_harassment')),
  action text not null check(action in ('revise','block','review')),
  severity integer not null check(severity between 1 and 100),
  match_mode text not null default 'word' check(match_mode in ('word','contains','compact')),
  term text not null check(char_length(term) between 2 and 200),
  language text not null default 'multi',
  label text not null check(char_length(label) between 2 and 160),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique(category,match_mode,term)
);

create table if not exists public.moderation_events(
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  surface text not null check(char_length(surface) between 2 and 100),
  decision text not null check(decision in ('revise','block','review','restricted')),
  category text not null check(category in ('profanity','insult','threat','violence','hate','sexual_harassment','restriction')),
  severity integer not null check(severity between 1 and 100),
  rule_id uuid references public.moderation_rules(id) on delete set null,
  text_hash text not null,
  excerpt text,
  status text not null default 'open' check(status in ('open','upheld','dismissed')),
  reviewed_by uuid references public.profiles(id) on delete set null,
  review_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create index if not exists moderation_events_user_idx on public.moderation_events(user_id,created_at desc);
create index if not exists moderation_events_open_idx on public.moderation_events(status,created_at desc);

create table if not exists public.moderation_user_state(
  user_id uuid primary key references public.profiles(id) on delete cascade,
  violations_30d integer not null default 0 check(violations_30d>=0),
  total_violations integer not null default 0 check(total_violations>=0),
  restricted_until timestamptz,
  review_required boolean not null default false,
  last_violation_at timestamptz,
  updated_at timestamptz not null default now()
);

create table if not exists public.moderation_reports(
  id uuid primary key default gen_random_uuid(),
  reporter_user_id uuid not null references public.profiles(id) on delete cascade,
  target_type text not null check(target_type in ('content_post','content_comment','message','market_post','job_posting','profile','other')),
  target_id uuid,
  reason text not null check(reason in ('profanity','insult','threat','violence','hate','sexual_harassment','spam','fraud','other')),
  details text,
  status text not null default 'open' check(status in ('open','reviewing','resolved','dismissed')),
  reviewed_by uuid references public.profiles(id) on delete set null,
  review_note text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create index if not exists moderation_reports_status_idx on public.moderation_reports(status,created_at desc);

alter table public.moderation_settings enable row level security;
alter table public.moderation_rules enable row level security;
alter table public.moderation_events enable row level security;
alter table public.moderation_user_state enable row level security;
alter table public.moderation_reports enable row level security;

revoke all on public.moderation_settings,public.moderation_rules,public.moderation_events,
  public.moderation_user_state,public.moderation_reports from anon,authenticated;
grant select on public.moderation_settings,public.moderation_rules,public.moderation_events,
  public.moderation_user_state,public.moderation_reports to authenticated;

drop policy if exists moderation_settings_admin_read on public.moderation_settings;
create policy moderation_settings_admin_read on public.moderation_settings for select to authenticated
using(public.platform_owner() or public.platform_has_permission('moderation.view'));

drop policy if exists moderation_rules_admin_read on public.moderation_rules;
create policy moderation_rules_admin_read on public.moderation_rules for select to authenticated
using(public.platform_owner() or public.platform_has_permission('moderation.view'));

drop policy if exists moderation_events_admin_read on public.moderation_events;
create policy moderation_events_admin_read on public.moderation_events for select to authenticated
using(public.platform_owner() or public.platform_has_permission('moderation.view'));

drop policy if exists moderation_user_state_admin_read on public.moderation_user_state;
create policy moderation_user_state_admin_read on public.moderation_user_state for select to authenticated
using(public.platform_owner() or public.platform_has_permission('moderation.view'));

drop policy if exists moderation_reports_admin_read on public.moderation_reports;
create policy moderation_reports_admin_read on public.moderation_reports for select to authenticated
using(public.platform_owner() or public.platform_has_permission('moderation.view') or reporter_user_id=auth.uid());

create or replace function public.normalize_moderation_text(p_text text)
returns text language plpgsql immutable set search_path=public as $$
declare v text;
begin
  v:=lower(coalesce(p_text,''));
  v:=replace(v,chr(8203),''); v:=replace(v,chr(8204),''); v:=replace(v,chr(8205),''); v:=replace(v,chr(65279),'');
  v:=replace(v,'@','a'); v:=replace(v,'$','s'); v:=replace(v,'0','o'); v:=replace(v,'1','i'); v:=replace(v,'3','e'); v:=replace(v,'4','a'); v:=replace(v,'5','s'); v:=replace(v,'7','t');
  v:=regexp_replace(v,'[^a-z0-9çğıöşüء-ي]+',' ','g');
  v:=regexp_replace(v,'([a-zçğıöşü])\1{2,}','\1\1','g');
  v:=regexp_replace(v,'\s+',' ','g');
  return trim(v);
end $$;

insert into public.moderation_rules(category,action,severity,match_mode,term,language,label) values
('profanity','revise',60,'word','amk','tr','Ağır küfür'),
('profanity','revise',60,'contains','amina koy','tr','Ağır küfür'),
('profanity','revise',65,'word','siktir','tr','Ağır küfür'),
('profanity','revise',65,'word','sikik','tr','Ağır küfür'),
('profanity','revise',70,'word','orospu','tr','Ağır küfür'),
('profanity','revise',65,'word','piç','tr','Ağır küfür'),
('insult','revise',55,'word','salak','tr','Hakaret'),
('insult','revise',55,'word','aptal','tr','Hakaret'),
('insult','revise',60,'word','gerizekalı','tr','Hakaret'),
('insult','revise',65,'word','şerefsiz','tr','Hakaret'),
('insult','revise',65,'word','haysiyetsiz','tr','Hakaret'),
('insult','revise',60,'word','alçak','tr','Hakaret'),
('threat','block',98,'contains','seni öldür','tr','Doğrudan tehdit'),
('threat','block',98,'contains','seni gebert','tr','Doğrudan tehdit'),
('threat','block',95,'contains','seni vur','tr','Şiddet tehdidi'),
('threat','block',98,'contains','seni bıçakla','tr','Şiddet tehdidi'),
('threat','block',99,'contains','aileni öldür','tr','Ağır tehdit'),
('violence','block',92,'contains','evini yak','tr','Şiddet tehdidi'),
('profanity','revise',65,'contains','fuck you','en','Ağır küfür'),
('profanity','revise',65,'contains','fuck off','en','Ağır küfür'),
('profanity','revise',70,'word','motherfucker','en','Ağır küfür'),
('insult','revise',55,'word','idiot','en','Hakaret'),
('insult','revise',55,'word','moron','en','Hakaret'),
('insult','revise',60,'word','asshole','en','Hakaret'),
('threat','block',98,'contains','kill you','en','Doğrudan tehdit'),
('threat','block',95,'contains','shoot you','en','Şiddet tehdidi'),
('threat','block',98,'contains','stab you','en','Şiddet tehdidi'),
('threat','block',92,'contains','beat you up','en','Şiddet tehdidi'),
('insult','revise',58,'contains','يا غبي','ar','Hakaret'),
('insult','revise',58,'contains','يا حمار','ar','Hakaret'),
('threat','block',98,'contains','سأقتلك','ar','Doğrudan tehdit'),
('threat','block',98,'contains','سوف أقتلك','ar','Doğrudan tehdit'),
('threat','block',92,'contains','سأضربك','ar','Şiddet tehdidi'),
('hate','block',100,'word','nigger','en','Nefret söylemi'),
('hate','block',100,'word','kike','en','Nefret söylemi'),
('hate','block',100,'word','faggot','en','Nefret söylemi'),
('sexual_harassment','block',90,'contains','send nudes','en','Cinsel taciz'),
('sexual_harassment','block',90,'contains','çıplak fotoğraf gönder','tr','Cinsel taciz')
on conflict(category,match_mode,term) do update set action=excluded.action,severity=excluded.severity,language=excluded.language,label=excluded.label,is_active=true;

create or replace function public.moderation_text_decision(p_text text)
returns table(decision text,category text,severity integer,rule_id uuid,rule_label text)
language plpgsql stable security definer set search_path=public as $$
declare normalized text:=public.normalize_moderation_text(p_text); compact text; r public.moderation_rules;
begin
  if normalized='' then return query select 'allow'::text,null::text,0::integer,null::uuid,null::text; return; end if;
  compact:=replace(normalized,' ','');
  select * into r from public.moderation_rules x
  where x.is_active and (
    (x.match_mode='word' and position(' '||public.normalize_moderation_text(x.term)||' ' in ' '||normalized||' ')>0)
    or (x.match_mode='contains' and position(public.normalize_moderation_text(x.term) in normalized)>0)
    or (x.match_mode='compact' and position(replace(public.normalize_moderation_text(x.term),' ','') in compact)>0)
  ) order by x.severity desc,x.created_at limit 1;
  if r.id is null then return query select 'allow'::text,null::text,0::integer,null::uuid,null::text;
  else return query select r.action,r.category,r.severity,r.id,r.label; end if;
end $$;

create or replace function public.moderate_and_record_user_text(p_surface text,p_text text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare actor uuid:=auth.uid(); d record; s public.moderation_settings; st public.moderation_user_state; event_id uuid; count_30d integer:=0; restriction_until timestamptz; user_message text;
begin
  if actor is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if char_length(coalesce(p_surface,'')) not between 2 and 100 or char_length(coalesce(p_text,''))>20000 then raise exception 'invalid moderation request'; end if;
  select * into s from public.moderation_settings where id=1;
  select * into st from public.moderation_user_state where user_id=actor;
  if st.restricted_until is not null and st.restricted_until>clock_timestamp() then
    insert into public.moderation_events(user_id,surface,decision,category,severity,text_hash,excerpt)
    values(actor,p_surface,'restricted','restriction',100,md5(coalesce(p_text,'')),left(p_text,500)) returning id into event_id;
    return jsonb_build_object('decision','restricted','category','restriction','severity',100,'event_id',event_id,'restricted_until',st.restricted_until,'user_message','WEONDU iletişim yetkiniz geçici olarak kısıtlı. Süre dolduktan sonra yeniden deneyin.');
  end if;
  select * into d from public.moderation_text_decision(p_text);
  if d.decision='allow' then return jsonb_build_object('decision','allow','category',null,'severity',0); end if;
  insert into public.moderation_events(user_id,surface,decision,category,severity,rule_id,text_hash,excerpt)
  values(actor,p_surface,d.decision,d.category,d.severity,d.rule_id,md5(coalesce(p_text,'')),left(p_text,500)) returning id into event_id;
  select count(*)::integer into count_30d from public.moderation_events
  where user_id=actor and category<>'restriction' and created_at>=clock_timestamp()-make_interval(days=>coalesce(s.repeat_window_days,30));
  if d.severity>=95 then restriction_until:=clock_timestamp()+make_interval(hours=>coalesce(s.severe_restrict_hours,72));
  elsif count_30d>=5 then restriction_until:=clock_timestamp()+interval '7 days';
  elsif count_30d>=coalesce(s.restrict_after_count,3) then restriction_until:=clock_timestamp()+make_interval(hours=>coalesce(s.restrict_hours,24));
  else restriction_until:=null; end if;
  insert into public.moderation_user_state(user_id,violations_30d,total_violations,restricted_until,review_required,last_violation_at,updated_at)
  values(actor,count_30d,1,restriction_until,(d.severity>=80 or count_30d>=coalesce(s.restrict_after_count,3)),clock_timestamp(),clock_timestamp())
  on conflict(user_id) do update set
    violations_30d=excluded.violations_30d,total_violations=moderation_user_state.total_violations+1,
    restricted_until=case when excluded.restricted_until is null then moderation_user_state.restricted_until when moderation_user_state.restricted_until is null then excluded.restricted_until else greatest(moderation_user_state.restricted_until,excluded.restricted_until) end,
    review_required=moderation_user_state.review_required or excluded.review_required,last_violation_at=excluded.last_violation_at,updated_at=clock_timestamp();
  user_message:=case
    when restriction_until is not null then 'Bu içerik gönderilmedi. WEONDU iletişim kurallarının tekrarlı veya ağır ihlali nedeniyle yazılı etkileşim yetkiniz geçici olarak kısıtlandı.'
    when d.decision='review' then 'Bu içerik yayımlanmadı ve yönetim incelemesine alındı.'
    when d.category in ('threat','violence','hate','sexual_harassment') then 'Bu içerik gönderilmedi. Tehdit, şiddet, nefret veya ağır taciz içeren ifadeler WEONDU’da yasaktır.'
    else 'Bu ifade WEONDU iletişim kurallarına uygun değil. Küfür, hakaret veya saldırgan dili kaldırarak yeniden yazın.' end;
  return jsonb_build_object('decision',d.decision,'category',d.category,'severity',d.severity,'event_id',event_id,'restricted_until',restriction_until,'user_message',user_message);
end $$;

create or replace function public.moderation_guard_columns()
returns trigger language plpgsql security definer set search_path=public as $$
declare combined text:=''; col text; d record; st public.moderation_user_state;
begin
  if auth.uid() is not null then
    select * into st from public.moderation_user_state where user_id=auth.uid();
    if st.restricted_until is not null and st.restricted_until>clock_timestamp() then raise exception 'WEONDU_MODERATION_RESTRICTED: yazılı etkileşim yetkiniz geçici olarak kısıtlı'; end if;
  end if;
  foreach col in array tg_argv loop combined:=combined||' '||coalesce(to_jsonb(new)->>col,''); end loop;
  select * into d from public.moderation_text_decision(combined);
  if d.decision<>'allow' then raise exception 'WEONDU_MODERATION_BLOCK: içerik iletişim kurallarına uygun değil'; end if;
  return new;
end $$;

drop trigger if exists trg_moderate_messages on public.messages;
create trigger trg_moderate_messages before insert or update of body on public.messages for each row execute function public.moderation_guard_columns('body');
drop trigger if exists trg_moderate_admin_message_threads on public.admin_message_threads;
create trigger trg_moderate_admin_message_threads before insert or update of subject on public.admin_message_threads for each row execute function public.moderation_guard_columns('subject');
drop trigger if exists trg_moderate_admin_message_entries on public.admin_message_entries;
create trigger trg_moderate_admin_message_entries before insert or update of body on public.admin_message_entries for each row execute function public.moderation_guard_columns('body');
drop trigger if exists trg_moderate_content_posts on public.content_posts;
create trigger trg_moderate_content_posts before insert or update of title,body on public.content_posts for each row execute function public.moderation_guard_columns('title','body');
drop trigger if exists trg_moderate_content_comments on public.content_comments;
create trigger trg_moderate_content_comments before insert or update of body on public.content_comments for each row execute function public.moderation_guard_columns('body');
drop trigger if exists trg_moderate_content_sends on public.content_sends;
create trigger trg_moderate_content_sends before insert or update of note on public.content_sends for each row execute function public.moderation_guard_columns('note');
drop trigger if exists trg_moderate_market_posts on public.market_posts;
create trigger trg_moderate_market_posts before insert or update of title,description,technical_requirements,verification_note on public.market_posts for each row execute function public.moderation_guard_columns('title','description','technical_requirements','verification_note');
drop trigger if exists trg_moderate_market_responses on public.market_responses;
create trigger trg_moderate_market_responses before insert or update of note on public.market_responses for each row execute function public.moderation_guard_columns('note');
drop trigger if exists trg_moderate_job_postings on public.job_postings;
create trigger trg_moderate_job_postings before insert or update of title,description,requirements on public.job_postings for each row execute function public.moderation_guard_columns('title','description','requirements');
drop trigger if exists trg_moderate_job_applications on public.job_applications;
create trigger trg_moderate_job_applications before insert or update of cover_note on public.job_applications for each row execute function public.moderation_guard_columns('cover_note');
drop trigger if exists trg_moderate_support_cases on public.support_cases;
create trigger trg_moderate_support_cases before insert or update of subject,description,resolution on public.support_cases for each row execute function public.moderation_guard_columns('subject','description','resolution');
drop trigger if exists trg_moderate_provider_ratings on public.provider_ratings;
create trigger trg_moderate_provider_ratings before insert or update of comment on public.provider_ratings for each row execute function public.moderation_guard_columns('comment');
drop trigger if exists trg_moderate_quotes on public.quotes;
create trigger trg_moderate_quotes before insert or update of notes on public.quotes for each row execute function public.moderation_guard_columns('notes');
drop trigger if exists trg_moderate_rental_requests on public.rental_requests;
create trigger trg_moderate_rental_requests before insert or update of item_name,specifications,delivery_address on public.rental_requests for each row execute function public.moderation_guard_columns('item_name','specifications','delivery_address');
drop trigger if exists trg_moderate_rental_offers on public.rental_offers;
create trigger trg_moderate_rental_offers before insert or update of notes on public.rental_offers for each row execute function public.moderation_guard_columns('notes');
drop trigger if exists trg_moderate_transfer_listings on public.transfer_listings;
create trigger trg_moderate_transfer_listings before insert or update of title,description,condition_notes,location_summary on public.transfer_listings for each row execute function public.moderation_guard_columns('title','description','condition_notes','location_summary');
drop trigger if exists trg_moderate_transfer_private on public.transfer_listing_private;
create trigger trg_moderate_transfer_private before insert or update of contact_note on public.transfer_listing_private for each row execute function public.moderation_guard_columns('contact_note');
drop trigger if exists trg_moderate_transfer_offers on public.transfer_offers;
create trigger trg_moderate_transfer_offers before insert or update of note on public.transfer_offers for each row execute function public.moderation_guard_columns('note');
drop trigger if exists trg_moderate_repair_requests on public.repair_requests;
create trigger trg_moderate_repair_requests before insert or update of description on public.repair_requests for each row execute function public.moderation_guard_columns('description');
drop trigger if exists trg_moderate_repair_jobs on public.repair_jobs;
create trigger trg_moderate_repair_jobs before insert or update of diagnosis,work_performed on public.repair_jobs for each row execute function public.moderation_guard_columns('diagnosis','work_performed');
drop trigger if exists trg_moderate_transaction_room_notes on public.transaction_room_notes;
create trigger trg_moderate_transaction_room_notes before insert or update of body on public.transaction_room_notes for each row execute function public.moderation_guard_columns('body');
drop trigger if exists trg_moderate_transaction_cases on public.transaction_cases;
create trigger trg_moderate_transaction_cases before insert or update of requested_resolution,description,admin_resolution on public.transaction_cases for each row execute function public.moderation_guard_columns('requested_resolution','description','admin_resolution');
drop trigger if exists trg_moderate_transaction_case_events on public.transaction_case_events;
create trigger trg_moderate_transaction_case_events before insert or update of body on public.transaction_case_events for each row execute function public.moderation_guard_columns('body');
drop trigger if exists trg_moderate_transaction_result on public.transaction_result_declarations;
create trigger trg_moderate_transaction_result before insert or update of summary on public.transaction_result_declarations for each row execute function public.moderation_guard_columns('summary');
drop trigger if exists trg_moderate_sourcing_projects on public.sourcing_projects;
create trigger trg_moderate_sourcing_projects before insert or update of notes on public.sourcing_projects for each row execute function public.moderation_guard_columns('notes');
drop trigger if exists trg_moderate_sourcing_shortlist on public.sourcing_shortlist;
create trigger trg_moderate_sourcing_shortlist before insert or update of note on public.sourcing_shortlist for each row execute function public.moderation_guard_columns('note');

create or replace function public.report_moderation_target(p_target_type text,p_target_id uuid,p_reason text,p_details text)
returns uuid language plpgsql security definer set search_path=public as $$
declare v uuid;
begin
  if auth.uid() is null or not public.is_active_user() then raise exception 'active account required'; end if;
  if p_target_type not in ('content_post','content_comment','message','market_post','job_posting','profile','other')
     or p_reason not in ('profanity','insult','threat','violence','hate','sexual_harassment','spam','fraud','other')
     or char_length(coalesce(p_details,''))>1500 then raise exception 'invalid report'; end if;
  insert into public.moderation_reports(reporter_user_id,target_type,target_id,reason,details)
  values(auth.uid(),p_target_type,p_target_id,p_reason,nullif(trim(coalesce(p_details,'')),'')) returning id into v;
  return v;
end $$;

create or replace function public.admin_review_moderation_event(p_event uuid,p_decision text,p_note text)
returns void language plpgsql security definer set search_path=public as $$
declare e public.moderation_events;
begin
  if not (public.platform_owner() or public.platform_has_permission('moderation.manage')) then raise exception 'not authorized'; end if;
  if p_decision not in ('uphold','dismiss') or char_length(coalesce(p_note,''))>1500 then raise exception 'invalid review'; end if;
  select * into e from public.moderation_events where id=p_event for update;
  if e.id is null then raise exception 'event not found'; end if;
  update public.moderation_events
  set status=case when p_decision='uphold' then 'upheld' else 'dismissed' end,
      reviewed_by=auth.uid(),review_note=nullif(trim(coalesce(p_note,'')),''),
      reviewed_at=clock_timestamp()
  where id=e.id;
  if p_decision='dismiss' then
    update public.moderation_user_state
    set violations_30d=greatest(0,violations_30d-1),review_required=false,restricted_until=null,updated_at=clock_timestamp()
    where user_id=e.user_id;
  end if;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'moderation_event_reviewed','moderation_event',e.id,jsonb_build_object('decision',p_decision,'user_id',e.user_id,'category',e.category));
end $$;

create or replace function public.admin_moderation_snapshot(p_period text)
returns jsonb language plpgsql stable security definer set search_path=public as $$
declare since_at timestamptz; result_value jsonb;
begin
  if not (public.platform_owner() or public.platform_has_permission('moderation.view')) then raise exception 'not authorized'; end if;
  since_at:=case when p_period='day' then date_trunc('day',clock_timestamp()) when p_period='month' then date_trunc('month',clock_timestamp()) else null end;
  if since_at is null then raise exception 'invalid period'; end if;
  select jsonb_build_object(
    'events',(select count(*) from public.moderation_events where created_at>=since_at),
    'blocked',(select count(*) from public.moderation_events where created_at>=since_at and decision in ('block','restricted')),
    'revise',(select count(*) from public.moderation_events where created_at>=since_at and decision='revise'),
    'review',(select count(*) from public.moderation_events where created_at>=since_at and decision='review'),
    'restricted_users',(select count(*) from public.moderation_user_state where restricted_until>clock_timestamp()),
    'review_required',(select count(*) from public.moderation_user_state where review_required),
    'open_reports',(select count(*) from public.moderation_reports where status in ('open','reviewing')),
    'by_category',coalesce((select jsonb_agg(jsonb_build_object('category',category,'count',count) order by count desc)
      from (select category,count(*)::bigint count from public.moderation_events where created_at>=since_at group by category) x),'[]'::jsonb)
  ) into result_value;
  return result_value;
end $$;

create or replace function public.owner_set_platform_admin_access(p_user uuid,p_permissions text[],p_active boolean,p_expires_at timestamptz,p_note text)
returns void language plpgsql security definer set search_path=public as $$
declare
  allowed constant text[]:=array[
    'dashboard.view','approvals.view','approvals.manage','users.view','users.manage',
    'compliance.view','compliance.manage','messages.view','messages.reply','trade.view','trade.manage',
    'advertising.view','advertising.manage','moderation.view','moderation.manage','queue.view','queue.manage'
  ];
  old_row public.platform_admin_members;
begin
  if not public.platform_owner() then raise exception 'owner access required'; end if;
  if p_user=auth.uid() then raise exception 'owner access cannot be delegated to self'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active) then raise exception 'active user required'; end if;
  if p_active and cardinality(coalesce(p_permissions,'{}'::text[]))<1 then raise exception 'at least one permission required'; end if;
  if exists(select 1 from unnest(coalesce(p_permissions,'{}'::text[])) x where not (x=any(allowed))) then raise exception 'invalid platform permission'; end if;
  if p_expires_at is not null and p_expires_at<=clock_timestamp() and p_active then raise exception 'active access expiry must be in the future'; end if;
  if char_length(coalesce(p_note,''))>1000 then raise exception 'note too long'; end if;
  select * into old_row from public.platform_admin_members where user_id=p_user;
  insert into public.platform_admin_members(user_id,permissions,active,expires_at,note,assigned_by,updated_at)
  values(p_user,array(select distinct x from unnest(coalesce(p_permissions,'{}'::text[])) x order by x),p_active,p_expires_at,nullif(trim(coalesce(p_note,'')),''),auth.uid(),clock_timestamp())
  on conflict(user_id) do update set permissions=excluded.permissions,active=excluded.active,expires_at=excluded.expires_at,note=excluded.note,assigned_by=auth.uid(),updated_at=clock_timestamp();
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_admin_access_updated','profile',p_user,jsonb_build_object(
    'old_permissions',coalesce(to_jsonb(old_row.permissions),'[]'::jsonb),'new_permissions',to_jsonb(coalesce(p_permissions,'{}'::text[])),
    'old_active',old_row.active,'new_active',p_active,'old_expires_at',old_row.expires_at,'new_expires_at',p_expires_at));
end $$;

revoke execute on function public.normalize_moderation_text(text),public.moderation_text_decision(text),public.moderation_guard_columns(),
  public.moderate_and_record_user_text(text,text),public.report_moderation_target(text,uuid,text,text),
  public.admin_review_moderation_event(uuid,text,text),public.admin_moderation_snapshot(text)
from public,anon,authenticated;
grant execute on function public.moderate_and_record_user_text(text,text),public.report_moderation_target(text,uuid,text,text) to authenticated;
grant execute on function public.admin_review_moderation_event(uuid,text,text),public.admin_moderation_snapshot(text) to authenticated;

commit;
