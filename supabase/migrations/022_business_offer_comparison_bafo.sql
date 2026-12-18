
begin;

create table if not exists public.market_offer_revisions(
  id uuid primary key default gen_random_uuid(),
  response_id uuid not null references public.market_responses(id) on delete cascade,
  round_no integer not null,
  phase text not null,
  amount numeric(16,2) not null,
  currency text not null,
  lead_time_days integer,
  note text,
  submitted_by uuid not null references public.profiles(id),
  submitted_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique(response_id,round_no),
  constraint market_offer_revision_round check(round_no in (1,2)),
  constraint market_offer_revision_phase check(phase in ('initial','bafo')),
  constraint market_offer_revision_amount check(amount>0),
  constraint market_offer_revision_currency check(currency in ('TRY','USD','EUR')),
  constraint market_offer_revision_lead check(lead_time_days is null or lead_time_days between 0 and 3650),
  constraint market_offer_revision_note_len check(note is null or char_length(note)<=4000)
);

create table if not exists public.market_bafo_requests(
  response_id uuid primary key references public.market_responses(id) on delete cascade,
  post_id uuid not null references public.market_posts(id) on delete cascade,
  requested_by uuid not null references public.profiles(id),
  deadline date not null,
  note text,
  status text not null default 'requested',
  requested_at timestamptz not null default now(),
  responded_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint market_bafo_status check(status in ('requested','submitted','cancelled')),
  constraint market_bafo_note_len check(note is null or char_length(note)<=3000)
);

create index if not exists market_offer_revisions_response_idx
on public.market_offer_revisions(response_id,round_no);

create index if not exists market_bafo_post_status_idx
on public.market_bafo_requests(post_id,status,deadline);

alter table public.market_offer_revisions enable row level security;
alter table public.market_bafo_requests enable row level security;

drop policy if exists market_offer_revisions_read on public.market_offer_revisions;
create policy market_offer_revisions_read on public.market_offer_revisions
for select to authenticated using(
  public.is_active_user() and exists(
    select 1 from public.market_responses r
    where r.id=response_id
      and (
        public.is_admin()
        or public.is_company_member(r.company_id)
        or public.owns_market_post(r.post_id)
      )
  )
);

drop policy if exists market_bafo_requests_read on public.market_bafo_requests;
create policy market_bafo_requests_read on public.market_bafo_requests
for select to authenticated using(
  public.is_active_user() and exists(
    select 1 from public.market_responses r
    where r.id=response_id
      and (
        public.is_admin()
        or public.is_company_member(r.company_id)
        or public.owns_market_post(r.post_id)
      )
  )
);

revoke all on public.market_offer_revisions,public.market_bafo_requests from anon,authenticated;
grant select on public.market_offer_revisions,public.market_bafo_requests to authenticated;

insert into public.market_offer_revisions(
  response_id,round_no,phase,amount,currency,lead_time_days,note,submitted_by,submitted_at
)
select r.id,1,'initial',r.amount,r.currency,r.lead_time_days,r.note,r.created_by,r.updated_at
from public.market_responses r
where r.response_kind='offer' and r.amount is not null
on conflict(response_id,round_no) do nothing;

create or replace function public.submit_market_response(
  p_post uuid,p_response_kind text,p_amount numeric,p_currency text,p_lead_time_days integer,p_note text
) returns uuid
language plpgsql security definer set search_path=public as $$
declare c uuid; owner_company uuid; v uuid;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'not authorized'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;
  select company_id into owner_company from public.market_posts where id=p_post and status='active' for update;
  if owner_company is null then raise exception 'post not available'; end if;
  if owner_company=c then raise exception 'own post response not allowed'; end if;

  if exists(
    select 1 from public.market_bafo_requests b
    join public.market_responses r on r.id=b.response_id
    where r.post_id=p_post and r.company_id=c and b.status in ('requested','submitted')
  ) then raise exception 'BAFO süreci başladı; normal teklif güncellenemez'; end if;

  if p_response_kind not in ('offer','interest')
    or (p_response_kind='offer' and (p_amount is null or p_amount<=0))
    or (p_response_kind='interest' and p_amount is not null)
    or p_currency not in ('TRY','USD','EUR')
    or (p_lead_time_days is not null and p_lead_time_days not between 0 and 3650)
    or char_length(coalesce(p_note,''))>4000
  then raise exception 'invalid response'; end if;

  insert into public.market_responses(post_id,company_id,created_by,response_kind,amount,currency,lead_time_days,note)
  values(p_post,c,auth.uid(),p_response_kind,p_amount,p_currency,p_lead_time_days,nullif(trim(coalesce(p_note,'')),''))
  on conflict(post_id,company_id) do update
  set created_by=auth.uid(),response_kind=excluded.response_kind,amount=excluded.amount,currency=excluded.currency,
      lead_time_days=excluded.lead_time_days,note=excluded.note,status='submitted',updated_at=clock_timestamp()
  returning id into v;

  if p_response_kind='offer' then
    insert into public.market_offer_revisions(
      response_id,round_no,phase,amount,currency,lead_time_days,note,submitted_by,submitted_at
    ) values(
      v,1,'initial',p_amount,p_currency,p_lead_time_days,nullif(trim(coalesce(p_note,'')),''),
      auth.uid(),clock_timestamp()
    )
    on conflict(response_id,round_no) do update set
      amount=excluded.amount,currency=excluded.currency,lead_time_days=excluded.lead_time_days,
      note=excluded.note,submitted_by=excluded.submitted_by,submitted_at=excluded.submitted_at;
  else
    delete from public.market_offer_revisions where response_id=v and round_no=1;
  end if;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_response','Yeni teklif / ilgi','Fırsat kaydınıza yeni bir yanıt geldi.','market_post',p_post
  from public.company_members cm
  where cm.company_id=owner_company and cm.user_id<>auth.uid();

  return v;
end $$;

create or replace function public.request_market_bafo(
  p_response uuid,p_deadline date,p_note text
) returns void
language plpgsql security definer set search_path=public as $$
declare r public.market_responses; p public.market_posts;
begin
  select * into r from public.market_responses where id=p_response for update;
  if r.id is null or r.status<>'submitted' or r.response_kind<>'offer'
  then raise exception 'offer not available'; end if;

  select * into p from public.market_posts where id=r.post_id for update;
  if p.id is null or p.status<>'active' or not public.is_company_member(p.company_id)
  then raise exception 'not authorized'; end if;

  if p_deadline is null or p_deadline<current_date
     or char_length(coalesce(p_note,''))>3000
  then raise exception 'invalid BAFO request'; end if;

  insert into public.market_bafo_requests(response_id,post_id,requested_by,deadline,note,status,requested_at,responded_at,updated_at)
  values(r.id,r.post_id,auth.uid(),p_deadline,nullif(trim(coalesce(p_note,'')),''),'requested',clock_timestamp(),null,clock_timestamp())
  on conflict(response_id) do update
  set requested_by=auth.uid(),deadline=excluded.deadline,note=excluded.note,updated_at=clock_timestamp()
  where public.market_bafo_requests.status='requested';

  if not found then raise exception 'BAFO already submitted or closed'; end if;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_bafo_requested','Nihai teklif (BAFO) istendi',
    'Teklifiniz için son ve en iyi teklif talep edildi. Son tarihe kadar nihai teklifinizi gönderin.',
    'market_post',r.post_id
  from public.company_members cm
  where cm.company_id=r.company_id and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_bafo_requested','market_response',r.id,
    jsonb_build_object('post_id',r.post_id,'deadline',p_deadline));
end $$;

create or replace function public.submit_market_bafo(
  p_response uuid,p_amount numeric,p_currency text,p_lead_time_days integer,p_note text
) returns void
language plpgsql security definer set search_path=public as $$
declare r public.market_responses; b public.market_bafo_requests; owner_company uuid;
begin
  select * into r from public.market_responses where id=p_response for update;
  if r.id is null or r.status<>'submitted' or r.response_kind<>'offer'
  then raise exception 'offer not available'; end if;
  if not public.is_company_member(r.company_id) then raise exception 'not authorized'; end if;

  select * into b from public.market_bafo_requests where response_id=r.id for update;
  if b.response_id is null or b.status<>'requested' then raise exception 'BAFO not requested'; end if;
  if b.deadline<current_date then raise exception 'BAFO deadline expired'; end if;

  if p_amount is null or p_amount<=0
     or p_currency not in ('TRY','USD','EUR')
     or (p_lead_time_days is not null and p_lead_time_days not between 0 and 3650)
     or char_length(coalesce(p_note,''))>4000
  then raise exception 'invalid BAFO'; end if;

  update public.market_responses
  set amount=p_amount,currency=p_currency,lead_time_days=p_lead_time_days,
      note=nullif(trim(coalesce(p_note,'')),''),updated_at=clock_timestamp()
  where id=r.id;

  insert into public.market_offer_revisions(
    response_id,round_no,phase,amount,currency,lead_time_days,note,submitted_by,submitted_at
  ) values(
    r.id,2,'bafo',p_amount,p_currency,p_lead_time_days,nullif(trim(coalesce(p_note,'')),''),
    auth.uid(),clock_timestamp()
  )
  on conflict(response_id,round_no) do update set
    amount=excluded.amount,currency=excluded.currency,lead_time_days=excluded.lead_time_days,
    note=excluded.note,submitted_by=excluded.submitted_by,submitted_at=excluded.submitted_at;

  update public.market_bafo_requests
  set status='submitted',responded_at=clock_timestamp(),updated_at=clock_timestamp()
  where response_id=r.id;

  select company_id into owner_company from public.market_posts where id=r.post_id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_bafo_submitted','Nihai teklif (BAFO) geldi',
    'Talebiniz için istenen son ve en iyi teklif gönderildi. Teklif karşılaştırma ekranından inceleyin.',
    'market_post',r.post_id
  from public.company_members cm
  where cm.company_id=owner_company and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'market_bafo_submitted','market_response',r.id,
    jsonb_build_object('post_id',r.post_id,'amount',p_amount,'currency',p_currency));
end $$;

create or replace function public.cancel_market_bafo(p_response uuid)
returns void
language plpgsql security definer set search_path=public as $$
declare r public.market_responses;
begin
  select * into r from public.market_responses where id=p_response;
  if r.id is null or not public.owns_market_post(r.post_id) then raise exception 'not authorized'; end if;

  update public.market_bafo_requests
  set status='cancelled',updated_at=clock_timestamp()
  where response_id=p_response and status='requested';

  if not found then raise exception 'BAFO cannot be cancelled'; end if;
end $$;

revoke execute on function public.request_market_bafo(uuid,date,text),
  public.submit_market_bafo(uuid,numeric,text,integer,text),
  public.cancel_market_bafo(uuid)
from public,anon;

grant execute on function public.request_market_bafo(uuid,date,text),
  public.submit_market_bafo(uuid,numeric,text,integer,text),
  public.cancel_market_bafo(uuid)
to authenticated;

commit;
