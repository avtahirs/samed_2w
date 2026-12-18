
begin;

create table if not exists public.transaction_performance_cards(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  evaluator_company_id uuid not null references public.companies(id),
  evaluated_company_id uuid not null references public.companies(id),
  created_by uuid not null references public.profiles(id),
  quality_score integer not null,
  delivery_score integer not null,
  communication_score integer not null,
  commercial_score integer not null,
  would_work_again boolean not null,
  comment text,
  created_at timestamptz not null default now(),
  unique(operation_id,evaluator_company_id),
  constraint performance_distinct_companies check(evaluator_company_id<>evaluated_company_id),
  constraint performance_quality check(quality_score between 1 and 5),
  constraint performance_delivery check(delivery_score between 1 and 5),
  constraint performance_communication check(communication_score between 1 and 5),
  constraint performance_commercial check(commercial_score between 1 and 5),
  constraint performance_comment_len check(comment is null or char_length(comment)<=3000)
);

create index if not exists transaction_performance_evaluated_idx
on public.transaction_performance_cards(evaluated_company_id,created_at desc);

create index if not exists transaction_performance_operation_idx
on public.transaction_performance_cards(operation_id,created_at);

alter table public.transaction_performance_cards enable row level security;

create or replace function public.can_view_performance_card(p_card uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.is_active_user() and exists(
    select 1
    from public.transaction_performance_cards c
    join public.transaction_rooms r on r.operation_id=c.operation_id
    where c.id=p_card
      and (
        public.is_admin()
        or c.evaluator_company_id=public.current_company_id()
        or (
          c.evaluated_company_id=public.current_company_id()
          and (
            exists(
              select 1 from public.transaction_performance_cards mine
              where mine.operation_id=c.operation_id
                and mine.evaluator_company_id=public.current_company_id()
            )
            or r.closed_at is not null and r.closed_at<=clock_timestamp()-interval '14 days'
          )
        )
      )
  )
$$;

drop policy if exists transaction_performance_cards_read on public.transaction_performance_cards;
create policy transaction_performance_cards_read on public.transaction_performance_cards
for select to authenticated using(public.can_view_performance_card(id));

revoke all on public.transaction_performance_cards from anon,authenticated;
grant select on public.transaction_performance_cards to authenticated;

create or replace function public.submit_transaction_performance(
  p_operation uuid,
  p_quality integer,
  p_delivery integer,
  p_communication integer,
  p_commercial integer,
  p_would_work_again boolean,
  p_comment text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  c uuid;
  other_company uuid;
  v uuid;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;

  select * into r
  from public.transaction_rooms
  where operation_id=p_operation
  for update;

  if r.operation_id is null
     or not public.can_access_transaction_room(p_operation)
     or r.status<>'completed'
  then raise exception 'completed transaction required'; end if;

  if c=r.owner_company_id then other_company:=r.counterparty_company_id;
  elsif c=r.counterparty_company_id then other_company:=r.owner_company_id;
  else raise exception 'not authorized';
  end if;

  if p_quality not between 1 and 5
     or p_delivery not between 1 and 5
     or p_communication not between 1 and 5
     or p_commercial not between 1 and 5
     or p_would_work_again is null
     or char_length(coalesce(p_comment,''))>3000
  then raise exception 'invalid performance card'; end if;

  insert into public.transaction_performance_cards(
    operation_id,evaluator_company_id,evaluated_company_id,created_by,
    quality_score,delivery_score,communication_score,commercial_score,
    would_work_again,comment
  )
  values(
    p_operation,c,other_company,auth.uid(),
    p_quality,p_delivery,p_communication,p_commercial,
    p_would_work_again,nullif(trim(coalesce(p_comment,'')),'')
  )
  returning id into v;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'transaction_performance_submitted','transaction_room',p_operation,
    jsonb_build_object(
      'performance_card_id',v,
      'evaluated_company_id',other_company,
      'overall_score',round((p_quality+p_delivery+p_communication+p_commercial)::numeric/4,2),
      'would_work_again',p_would_work_again
    )
  );

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'transaction_performance','İşlem sonrası performans kartı',
    'Tamamlanan işlem için karşı taraf performans kartını gönderdi. Kendi kartınızı gönderdikten sonra karşılıklı değerlendirme görünür olur.',
    'transaction_room',p_operation
  from public.company_members cm
  where cm.company_id=other_company and cm.user_id<>auth.uid();

  return v;
exception
  when unique_violation then
    raise exception 'performance card already submitted';
end $$;

create or replace function public.transaction_performance_status(p_operation uuid)
returns table(
  my_card_id uuid,
  my_quality integer,
  my_delivery integer,
  my_communication integer,
  my_commercial integer,
  my_would_work_again boolean,
  my_comment text,
  my_created_at timestamptz,
  counterparty_card_id uuid,
  counterparty_quality integer,
  counterparty_delivery integer,
  counterparty_communication integer,
  counterparty_commercial integer,
  counterparty_would_work_again boolean,
  counterparty_comment text,
  counterparty_created_at timestamptz,
  counterparty_visible boolean
)
language plpgsql stable security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  c uuid;
  other_company uuid;
  mine public.transaction_performance_cards;
  theirs public.transaction_performance_cards;
  can_see boolean;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if c is null or r.operation_id is null or not public.can_access_transaction_room(p_operation)
  then raise exception 'not authorized'; end if;

  if c=r.owner_company_id then other_company:=r.counterparty_company_id;
  elsif c=r.counterparty_company_id then other_company:=r.owner_company_id;
  else raise exception 'not authorized';
  end if;

  select * into mine
  from public.transaction_performance_cards
  where operation_id=p_operation and evaluator_company_id=c;

  select * into theirs
  from public.transaction_performance_cards
  where operation_id=p_operation and evaluator_company_id=other_company;

  can_see:=mine.id is not null
    or (r.closed_at is not null and r.closed_at<=clock_timestamp()-interval '14 days');

  return query select
    mine.id,mine.quality_score,mine.delivery_score,mine.communication_score,mine.commercial_score,
    mine.would_work_again,mine.comment,mine.created_at,
    case when can_see then theirs.id else null end,
    case when can_see then theirs.quality_score else null end,
    case when can_see then theirs.delivery_score else null end,
    case when can_see then theirs.communication_score else null end,
    case when can_see then theirs.commercial_score else null end,
    case when can_see then theirs.would_work_again else null end,
    case when can_see then theirs.comment else null end,
    case when can_see then theirs.created_at else null end,
    can_see;
end $$;

create or replace function public.company_performance_summary(p_company uuid)
returns table(
  completed_operations integer,
  performance_cards integer,
  avg_quality numeric,
  avg_delivery numeric,
  avg_communication numeric,
  avg_commercial numeric,
  avg_overall numeric,
  would_work_again_rate numeric
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not public.can_view_company_capability(p_company) and not public.is_company_member(p_company)
  then raise exception 'not authorized'; end if;

  return query
  select
    (
      select count(*)::integer
      from public.transaction_rooms r
      where r.status='completed'
        and (r.owner_company_id=p_company or r.counterparty_company_id=p_company)
    ),
    count(c.id)::integer,
    round(avg(c.quality_score)::numeric,2),
    round(avg(c.delivery_score)::numeric,2),
    round(avg(c.communication_score)::numeric,2),
    round(avg(c.commercial_score)::numeric,2),
    round(avg((c.quality_score+c.delivery_score+c.communication_score+c.commercial_score)::numeric/4),2),
    round(100*avg(case when c.would_work_again then 1 else 0 end)::numeric,1)
  from public.transaction_performance_cards c
  where c.evaluated_company_id=p_company;
end $$;

revoke execute on function public.submit_transaction_performance(uuid,integer,integer,integer,integer,boolean,text),
  public.transaction_performance_status(uuid),
  public.company_performance_summary(uuid)
from public,anon;

grant execute on function public.submit_transaction_performance(uuid,integer,integer,integer,integer,boolean,text),
  public.transaction_performance_status(uuid),
  public.company_performance_summary(uuid)
to authenticated;

commit;
