-- WEONDU Faz 1 — Connect Lite
-- Opportunity / transaction-linked meeting coordination without becoming a messaging product.
begin;

insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('connect.request','Connect Görüşmesi İste','Fırsat veya işlem bağlamında WEONDU Connect görüşme talebi oluşturabilir.','trade',46),
  ('connect.respond','Connect Görüşmesini Yönet','Şirkete gelen WEONDU Connect görüşme taleplerini kabul/ret edebilir ve görüşme ayrıntılarını yönetebilir.','trade',47)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','connect.request'),
  ('manager','connect.respond'),
  ('procurement','connect.request'),
  ('procurement','connect.respond'),
  ('operations','connect.request'),
  ('operations','connect.respond')
on conflict do nothing;

create table if not exists public.connect_sessions(
  id uuid primary key default gen_random_uuid(),
  context_type text not null check(context_type in ('market_response','transaction_room')),
  market_response_id uuid references public.market_responses(id) on delete cascade,
  operation_id uuid references public.transaction_rooms(operation_id) on delete cascade,
  requester_company_id uuid not null references public.companies(id) on delete cascade,
  recipient_company_id uuid not null references public.companies(id) on delete cascade,
  requested_by uuid not null references public.profiles(id),
  responded_by uuid references public.profiles(id),
  status text not null default 'requested' check(status in ('requested','accepted','declined','cancelled','completed')),
  requested_start timestamptz not null,
  scheduled_start timestamptz,
  duration_minutes integer not null default 30,
  agenda text,
  meeting_url text,
  response_note text,
  responded_at timestamptz,
  cancelled_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint connect_distinct_companies check(requester_company_id<>recipient_company_id),
  constraint connect_context_exactly_one check(
    (context_type='market_response' and market_response_id is not null and operation_id is null)
    or (context_type='transaction_room' and operation_id is not null and market_response_id is null)
  ),
  constraint connect_duration check(duration_minutes between 15 and 120),
  constraint connect_agenda_len check(agenda is null or char_length(agenda)<=1200),
  constraint connect_response_note_len check(response_note is null or char_length(response_note)<=1200),
  constraint connect_url_len check(meeting_url is null or char_length(meeting_url)<=1000),
  constraint connect_url_scheme check(meeting_url is null or meeting_url ~* '^https://'),
  foreign key(requester_company_id,requested_by) references public.company_members(company_id,user_id) on delete restrict
);

create unique index if not exists connect_market_active_unique
  on public.connect_sessions(market_response_id,requester_company_id,recipient_company_id)
  where context_type='market_response' and status in ('requested','accepted');

create unique index if not exists connect_operation_active_unique
  on public.connect_sessions(operation_id,requester_company_id,recipient_company_id)
  where context_type='transaction_room' and status in ('requested','accepted');

create index if not exists connect_requester_idx
  on public.connect_sessions(requester_company_id,status,updated_at desc);
create index if not exists connect_recipient_idx
  on public.connect_sessions(recipient_company_id,status,updated_at desc);
create index if not exists connect_schedule_idx
  on public.connect_sessions(status,scheduled_start);

alter table public.connect_sessions enable row level security;
revoke all on public.connect_sessions from anon,authenticated;
grant select on public.connect_sessions to authenticated;

create or replace function public.can_access_connect_session(p_session uuid,p_user uuid default auth.uid())
returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.is_active_user() and exists(
    select 1
    from public.connect_sessions s
    join public.company_members cm on cm.user_id=p_user
      and cm.company_id in (s.requester_company_id,s.recipient_company_id)
    where s.id=p_session
  )
$$;

drop policy if exists connect_sessions_read on public.connect_sessions;
create policy connect_sessions_read on public.connect_sessions
for select to authenticated using(public.can_access_connect_session(id,auth.uid()));

create or replace function public.create_connect_session(
  p_market_response uuid,
  p_operation uuid,
  p_requested_start timestamptz,
  p_duration_minutes integer,
  p_agenda text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  requester_company uuid;
  recipient_company uuid;
  context_value text;
  r public.market_responses;
  p public.market_posts;
  room public.transaction_rooms;
  v uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('connect.request')
  then raise exception 'connect.request permission required'; end if;

  if (p_market_response is null and p_operation is null)
     or (p_market_response is not null and p_operation is not null)
  then raise exception 'exactly one Connect context is required'; end if;

  if p_requested_start is null
     or p_requested_start<clock_timestamp()+interval '5 minutes'
     or p_requested_start>clock_timestamp()+interval '90 days'
     or coalesce(p_duration_minutes,0) not between 15 and 120
     or char_length(coalesce(p_agenda,''))>1200
  then raise exception 'invalid Connect request'; end if;

  if p_market_response is not null then
    select * into r from public.market_responses where id=p_market_response;
    if r.id is null or r.status not in ('submitted','accepted')
    then raise exception 'market response not available for Connect'; end if;

    select * into p from public.market_posts where id=r.post_id;
    if p.id is null or p.status not in ('active','matched')
    then raise exception 'market post not available for Connect'; end if;

    if c=p.company_id then
      requester_company:=c;
      recipient_company:=r.company_id;
    elsif c=r.company_id then
      requester_company:=c;
      recipient_company:=p.company_id;
    else
      raise exception 'not a party to this market response';
    end if;
    context_value:='market_response';
  else
    select * into room from public.transaction_rooms where operation_id=p_operation;
    if room.operation_id is null or room.status<>'open'
    then raise exception 'open transaction room required for Connect'; end if;

    if c=room.owner_company_id then
      requester_company:=c;
      recipient_company:=room.counterparty_company_id;
    elsif c=room.counterparty_company_id then
      requester_company:=c;
      recipient_company:=room.owner_company_id;
    else
      raise exception 'not a party to this transaction room';
    end if;
    context_value:='transaction_room';
  end if;

  if exists(
    select 1 from public.connect_sessions s
    where s.context_type=context_value
      and ((context_value='market_response' and s.market_response_id=p_market_response)
        or (context_value='transaction_room' and s.operation_id=p_operation))
      and s.status in ('requested','accepted')
      and s.requester_company_id in (requester_company,recipient_company)
      and s.recipient_company_id in (requester_company,recipient_company)
  ) then raise exception 'active Connect session already exists for this context'; end if;

  insert into public.connect_sessions(
    context_type,market_response_id,operation_id,requester_company_id,recipient_company_id,
    requested_by,status,requested_start,duration_minutes,agenda
  ) values(
    context_value,p_market_response,p_operation,requester_company,recipient_company,
    auth.uid(),'requested',p_requested_start,p_duration_minutes,nullif(trim(coalesce(p_agenda,'')),'')
  ) returning id into v;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'connect_request','WEONDU Connect görüşme talebi',
    'Şirketinize fırsat/işlem bağlantılı bir görüşme talebi geldi. Connect alanından yanıtlayabilirsiniz.',
    'connect_session',v
  from public.company_members cm
  join public.profiles pr on pr.id=cm.user_id and pr.is_active
  where cm.company_id=recipient_company and cm.user_id<>auth.uid()
    and public.company_user_has_permission(recipient_company,cm.user_id,'connect.respond');

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'connect_session_requested','connect_session',v,
    jsonb_build_object(
      'context_type',context_value,
      'market_response_id',p_market_response,
      'operation_id',p_operation,
      'requester_company_id',requester_company,
      'recipient_company_id',recipient_company,
      'requested_start',p_requested_start,
      'duration_minutes',p_duration_minutes
    ));

  return v;
end $$;

create or replace function public.respond_connect_session(
  p_session uuid,
  p_decision text,
  p_scheduled_start timestamptz,
  p_duration_minutes integer,
  p_meeting_url text,
  p_response_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare s public.connect_sessions; c uuid; url_value text;
begin
  c:=public.current_company_id();
  select * into s from public.connect_sessions where id=p_session for update;
  if s.id is null or s.status<>'requested'
     or c<>s.recipient_company_id
     or not public.current_company_has_permission('connect.respond')
  then raise exception 'Connect response permission required'; end if;

  if p_decision not in ('accept','decline')
     or char_length(coalesce(p_response_note,''))>1200
  then raise exception 'invalid Connect response'; end if;

  if p_decision='accept' then
    if p_scheduled_start is null
       or p_scheduled_start<clock_timestamp()+interval '2 minutes'
       or p_scheduled_start>clock_timestamp()+interval '90 days'
       or coalesce(p_duration_minutes,0) not between 15 and 120
    then raise exception 'invalid Connect schedule'; end if;

    url_value:=nullif(trim(coalesce(p_meeting_url,'')),'');
    if url_value is not null and (char_length(url_value)>1000 or url_value !~* '^https://')
    then raise exception 'Connect meeting URL must use https'; end if;

    update public.connect_sessions set
      status='accepted',responded_by=auth.uid(),responded_at=clock_timestamp(),
      scheduled_start=p_scheduled_start,duration_minutes=p_duration_minutes,
      meeting_url=url_value,response_note=nullif(trim(coalesce(p_response_note,'')),''),
      updated_at=clock_timestamp()
    where id=s.id;
  else
    update public.connect_sessions set
      status='declined',responded_by=auth.uid(),responded_at=clock_timestamp(),
      response_note=nullif(trim(coalesce(p_response_note,'')),''),
      updated_at=clock_timestamp()
    where id=s.id;
  end if;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,
    case when p_decision='accept' then 'connect_accepted' else 'connect_declined' end,
    case when p_decision='accept' then 'Connect görüşmesi kabul edildi' else 'Connect görüşmesi reddedildi' end,
    case when p_decision='accept'
      then 'Connect görüşmeniz planlandı. Tarih ve erişim bilgilerini Connect alanından görebilirsiniz.'
      else 'Connect görüşme talebiniz karşı tarafça reddedildi.' end,
    'connect_session',s.id
  from public.company_members cm
  join public.profiles pr on pr.id=cm.user_id and pr.is_active
  where cm.company_id=s.requester_company_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),
    case when p_decision='accept' then 'connect_session_accepted' else 'connect_session_declined' end,
    'connect_session',s.id,
    jsonb_build_object(
      'scheduled_start',case when p_decision='accept' then p_scheduled_start else null end,
      'duration_minutes',case when p_decision='accept' then p_duration_minutes else null end,
      'meeting_url_set',case when p_decision='accept' then url_value is not null else false end
    ));
end $$;

create or replace function public.update_connect_session_details(
  p_session uuid,p_scheduled_start timestamptz,p_duration_minutes integer,p_meeting_url text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare s public.connect_sessions; c uuid; url_value text;
begin
  c:=public.current_company_id();
  select * into s from public.connect_sessions where id=p_session for update;
  if s.id is null or s.status<>'accepted'
     or c not in (s.requester_company_id,s.recipient_company_id)
     or not (
       (c=s.requester_company_id and public.current_company_has_permission('connect.request'))
       or (c=s.recipient_company_id and public.current_company_has_permission('connect.respond'))
     )
  then raise exception 'Connect management permission required'; end if;

  if p_scheduled_start is null
     or p_scheduled_start<clock_timestamp()+interval '2 minutes'
     or p_scheduled_start>clock_timestamp()+interval '90 days'
     or coalesce(p_duration_minutes,0) not between 15 and 120
  then raise exception 'invalid Connect schedule'; end if;

  url_value:=nullif(trim(coalesce(p_meeting_url,'')),'');
  if url_value is not null and (char_length(url_value)>1000 or url_value !~* '^https://')
  then raise exception 'Connect meeting URL must use https'; end if;

  update public.connect_sessions set
    scheduled_start=p_scheduled_start,duration_minutes=p_duration_minutes,
    meeting_url=url_value,updated_at=clock_timestamp()
  where id=s.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'connect_updated','Connect görüşmesi güncellendi',
    'Planlanan Connect görüşmesinin tarih veya erişim bilgileri güncellendi.',
    'connect_session',s.id
  from public.company_members cm
  join public.profiles pr on pr.id=cm.user_id and pr.is_active
  where cm.company_id in (s.requester_company_id,s.recipient_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'connect_session_updated','connect_session',s.id,
    jsonb_build_object('scheduled_start',p_scheduled_start,'duration_minutes',p_duration_minutes,'meeting_url_set',url_value is not null));
end $$;

create or replace function public.cancel_connect_session(p_session uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare s public.connect_sessions; c uuid;
begin
  c:=public.current_company_id();
  select * into s from public.connect_sessions where id=p_session for update;
  if s.id is null
     or s.status not in ('requested','accepted')
     or c not in (s.requester_company_id,s.recipient_company_id)
     or not (
       (c=s.requester_company_id and public.current_company_has_permission('connect.request'))
       or (c=s.recipient_company_id and public.current_company_has_permission('connect.respond'))
     )
  then raise exception 'Connect cancellation permission required'; end if;

  update public.connect_sessions set
    status='cancelled',cancelled_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=s.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'connect_cancelled','Connect görüşmesi iptal edildi',
    'Planlanan Connect görüşmesi taraflardan biri tarafından iptal edildi.',
    'connect_session',s.id
  from public.company_members cm
  join public.profiles pr on pr.id=cm.user_id and pr.is_active
  where cm.company_id in (s.requester_company_id,s.recipient_company_id)
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'connect_session_cancelled','connect_session',s.id,'{}'::jsonb);
end $$;

create or replace function public.complete_connect_session(p_session uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare s public.connect_sessions; c uuid;
begin
  c:=public.current_company_id();
  select * into s from public.connect_sessions where id=p_session for update;
  if s.id is null or s.status<>'accepted'
     or c not in (s.requester_company_id,s.recipient_company_id)
     or not (
       (c=s.requester_company_id and public.current_company_has_permission('connect.request'))
       or (c=s.recipient_company_id and public.current_company_has_permission('connect.respond'))
     )
  then raise exception 'Connect completion permission required'; end if;

  if s.scheduled_start is null or clock_timestamp()<s.scheduled_start-interval '15 minutes'
  then raise exception 'Connect session cannot be completed before the meeting window'; end if;

  update public.connect_sessions set
    status='completed',completed_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=s.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'connect_session_completed','connect_session',s.id,'{}'::jsonb);
end $$;

create or replace function public.my_connect_sessions()
returns table(
  id uuid,context_type text,market_response_id uuid,operation_id uuid,
  requester_company_id uuid,recipient_company_id uuid,status text,
  requested_start timestamptz,scheduled_start timestamptz,duration_minutes integer,
  agenda text,meeting_url text,response_note text,created_at timestamptz,updated_at timestamptz,
  direction text,context_title text,context_href text,counterparty_label text
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null then return; end if;

  return query
  select
    s.id,s.context_type,s.market_response_id,s.operation_id,
    s.requester_company_id,s.recipient_company_id,s.status,
    s.requested_start,s.scheduled_start,s.duration_minutes,
    s.agenda,s.meeting_url,s.response_note,s.created_at,s.updated_at,
    case when s.requester_company_id=c then 'outgoing' else 'incoming' end,
    case
      when s.context_type='market_response' then coalesce(mp.title,'Fırsat görüşmesi')
      else coalesce(
        case tr.module_code
          when 'market' then (select x.title from public.market_posts x where x.id=tr.operation_id)
          when 'rental' then (select x.item_name from public.rental_requests x where x.id=tr.operation_id)
          when 'transfer' then (select x.title from public.transfer_listings x where x.id=tr.operation_id)
          else 'İşlem görüşmesi'
        end,'İşlem görüşmesi')
    end,
    case
      when s.context_type='market_response' then '/firsatlar/'||mr.post_id::text
      else '/islemler/'||s.operation_id::text
    end,
    case
      when s.context_type='transaction_room' then
        case when c=tr.owner_company_id then cc.name else oc.name end
      when s.context_type='market_response' and mp.status='matched' then
        case when c=mp.company_id then rc.name else pc.name end
      else
        case when c=mp.company_id then 'Teklif veren şirket' else 'Fırsat sahibi şirket' end
    end
  from public.connect_sessions s
  left join public.market_responses mr on mr.id=s.market_response_id
  left join public.market_posts mp on mp.id=mr.post_id
  left join public.companies pc on pc.id=mp.company_id
  left join public.companies rc on rc.id=mr.company_id
  left join public.transaction_rooms tr on tr.operation_id=s.operation_id
  left join public.companies oc on oc.id=tr.owner_company_id
  left join public.companies cc on cc.id=tr.counterparty_company_id
  where c in (s.requester_company_id,s.recipient_company_id)
  order by
    case s.status when 'requested' then 0 when 'accepted' then 1 else 2 end,
    coalesce(s.scheduled_start,s.requested_start) asc,
    s.updated_at desc;
end $$;

create or replace function public.connect_session_detail(p_session uuid)
returns table(
  id uuid,context_type text,market_response_id uuid,operation_id uuid,
  requester_company_id uuid,recipient_company_id uuid,status text,
  requested_start timestamptz,scheduled_start timestamptz,duration_minutes integer,
  agenda text,meeting_url text,response_note text,requested_by uuid,responded_by uuid,
  requester_name text,responded_name text,created_at timestamptz,responded_at timestamptz,
  completed_at timestamptz,direction text,context_title text,context_href text,counterparty_label text,
  can_respond boolean,can_manage boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid; s public.connect_sessions;
begin
  c:=public.current_company_id();
  select * into s from public.connect_sessions where id=p_session;
  if s.id is null or c not in (s.requester_company_id,s.recipient_company_id)
  then raise exception 'not authorized'; end if;

  return query
  select
    s.id,s.context_type,s.market_response_id,s.operation_id,
    s.requester_company_id,s.recipient_company_id,s.status,
    s.requested_start,s.scheduled_start,s.duration_minutes,
    s.agenda,s.meeting_url,s.response_note,s.requested_by,s.responded_by,
    rp.full_name,ap.full_name,s.created_at,s.responded_at,s.completed_at,
    case when s.requester_company_id=c then 'outgoing' else 'incoming' end,
    case
      when s.context_type='market_response' then coalesce(mp.title,'Fırsat görüşmesi')
      else coalesce(
        case tr.module_code
          when 'market' then (select x.title from public.market_posts x where x.id=tr.operation_id)
          when 'rental' then (select x.item_name from public.rental_requests x where x.id=tr.operation_id)
          when 'transfer' then (select x.title from public.transfer_listings x where x.id=tr.operation_id)
          else 'İşlem görüşmesi'
        end,'İşlem görüşmesi')
    end,
    case
      when s.context_type='market_response' then '/firsatlar/'||mr.post_id::text
      else '/islemler/'||s.operation_id::text
    end,
    case
      when s.context_type='transaction_room' then
        case when c=tr.owner_company_id then cc.name else oc.name end
      when s.context_type='market_response' and mp.status='matched' then
        case when c=mp.company_id then rc.name else pc.name end
      else
        case when c=mp.company_id then 'Teklif veren şirket' else 'Fırsat sahibi şirket' end
    end,
    c=s.recipient_company_id
      and s.status='requested'
      and public.current_company_has_permission('connect.respond'),
    s.status in ('requested','accepted')
      and (
        (c=s.requester_company_id and public.current_company_has_permission('connect.request'))
        or (c=s.recipient_company_id and public.current_company_has_permission('connect.respond'))
      )
  from public.connect_sessions s
  left join public.market_responses mr on mr.id=s.market_response_id
  left join public.market_posts mp on mp.id=mr.post_id
  left join public.companies pc on pc.id=mp.company_id
  left join public.companies rc on rc.id=mr.company_id
  left join public.transaction_rooms tr on tr.operation_id=s.operation_id
  left join public.companies oc on oc.id=tr.owner_company_id
  left join public.companies cc on cc.id=tr.counterparty_company_id
  left join public.profiles rp on rp.id=s.requested_by
  left join public.profiles ap on ap.id=s.responded_by
  where s.id=p_session;
end $$;

revoke execute on function public.can_access_connect_session(uuid,uuid) from public,anon,authenticated;

revoke execute on function
  public.create_connect_session(uuid,uuid,timestamptz,integer,text),
  public.respond_connect_session(uuid,text,timestamptz,integer,text,text),
  public.update_connect_session_details(uuid,timestamptz,integer,text),
  public.cancel_connect_session(uuid),
  public.complete_connect_session(uuid),
  public.my_connect_sessions(),
  public.connect_session_detail(uuid)
from public,anon;

grant execute on function
  public.create_connect_session(uuid,uuid,timestamptz,integer,text),
  public.respond_connect_session(uuid,text,timestamptz,integer,text,text),
  public.update_connect_session_details(uuid,timestamptz,integer,text),
  public.cancel_connect_session(uuid),
  public.complete_connect_session(uuid),
  public.my_connect_sessions(),
  public.connect_session_detail(uuid)
to authenticated;

commit;
