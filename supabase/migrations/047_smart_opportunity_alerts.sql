begin;

-- Smart Opportunity Alerts: saved search -> scored market match -> notification/digest
alter table public.saved_searches
  add column if not exists category text,
  add column if not exists city text,
  add column if not exists alert_frequency text not null default 'instant',
  add column if not exists min_match_score integer not null default 60,
  add column if not exists last_digest_at timestamptz;

alter table public.saved_searches drop constraint if exists saved_search_category_len;
alter table public.saved_searches add constraint saved_search_category_len
  check(category is null or char_length(category)<=120);
alter table public.saved_searches drop constraint if exists saved_search_city_len;
alter table public.saved_searches add constraint saved_search_city_len
  check(city is null or char_length(city)<=100);
alter table public.saved_searches drop constraint if exists saved_search_alert_frequency;
alter table public.saved_searches add constraint saved_search_alert_frequency
  check(alert_frequency in ('instant','daily','weekly'));
alter table public.saved_searches drop constraint if exists saved_search_min_score;
alter table public.saved_searches add constraint saved_search_min_score
  check(min_match_score between 40 and 95);

create table if not exists public.opportunity_alert_matches(
  id uuid primary key default gen_random_uuid(),
  saved_search_id uuid not null references public.saved_searches(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  post_id uuid not null references public.market_posts(id) on delete cascade,
  match_score integer not null,
  reasons jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  notified_at timestamptz,
  digest_delivered_at timestamptz,
  unique(saved_search_id,post_id),
  constraint opportunity_alert_score_range check(match_score between 0 and 100),
  constraint opportunity_alert_reasons_array check(jsonb_typeof(reasons)='array')
);

create index if not exists opportunity_alert_company_created_idx
  on public.opportunity_alert_matches(company_id,created_at desc);
create index if not exists opportunity_alert_pending_idx
  on public.opportunity_alert_matches(saved_search_id,digest_delivered_at,created_at desc);

alter table public.opportunity_alert_matches enable row level security;
drop policy if exists opportunity_alert_matches_read on public.opportunity_alert_matches;
create policy opportunity_alert_matches_read on public.opportunity_alert_matches
for select to authenticated using(
  public.is_active_user() and public.is_company_member(company_id)
);
revoke all on public.opportunity_alert_matches from anon,authenticated;
grant select on public.opportunity_alert_matches to authenticated;

create or replace function public.saved_search_filter_matches(p_filter text,p_kind text)
returns boolean
language sql immutable set search_path=public
as $$
  select case p_filter
    when 'all' then p_kind in ('goods_demand','goods_supply','service_demand','service_supply')
    when 'demand' then p_kind in ('goods_demand','service_demand')
    when 'supply' then p_kind in ('goods_supply','service_supply')
    when 'goods' then p_kind in ('goods_demand','goods_supply')
    when 'services' then p_kind in ('service_demand','service_supply')
    else false
  end
$$;

create or replace function public.evaluate_saved_search_match(p_search uuid,p_post uuid)
returns table(match_score integer,reasons jsonb)
language plpgsql stable security definer set search_path=public
as $$
declare
  s public.saved_searches;
  p public.market_posts;
  filter_score integer:=0;
  query_score integer:=0;
  category_score integer:=0;
  city_score integer:=0;
  token_count integer:=0;
  matched_count integer:=0;
  haystack text;
  reason_list jsonb:='[]'::jsonb;
begin
  select * into s from public.saved_searches where id=p_search and is_active;
  select * into p from public.market_posts where id=p_post and status='active';
  if s.id is null or p.id is null or s.company_id=p.company_id then
    return query select 0,'[]'::jsonb; return;
  end if;

  if not public.saved_search_filter_matches(s.filter_type,p.kind) then
    return query select 0,'[]'::jsonb; return;
  end if;
  filter_score:=30;
  reason_list:=reason_list||jsonb_build_array(jsonb_build_object('code','type','label','Tür eşleşiyor','points',filter_score));

  haystack:=lower(concat_ws(' ',
    p.title,p.category,p.description,p.technical_requirements,p.city,p.country,
    array_to_string(coalesce(p.target_markets,'{}'::text[]),' ')
  ));

  if nullif(trim(coalesce(s.query_text,'')),'') is not null then
    select count(*)::integer,
           count(*) filter(where haystack like '%'||token||'%')::integer
    into token_count,matched_count
    from (
      select distinct token
      from regexp_split_to_table(
        regexp_replace(lower(s.query_text),'[^[:alnum:]çğıöşü]+',' ','g'),
        '\s+'
      ) token
      where char_length(token)>=2
      limit 12
    ) q;

    if token_count>0 then
      query_score:=round(40.0*matched_count/token_count)::integer;
      if query_score>0 then
        reason_list:=reason_list||jsonb_build_array(jsonb_build_object(
          'code','keywords','label',matched_count||'/'||token_count||' arama terimi eşleşiyor','points',query_score
        ));
      end if;
    end if;
  else
    query_score:=15;
    reason_list:=reason_list||jsonb_build_array(jsonb_build_object('code','broad','label','Geniş kayıtlı arama','points',query_score));
  end if;

  if nullif(trim(coalesce(s.category,'')),'') is not null then
    if lower(p.category)=lower(trim(s.category)) then category_score:=20;
    elsif lower(p.category) like '%'||lower(trim(s.category))||'%'
       or lower(trim(s.category)) like '%'||lower(p.category)||'%' then category_score:=12;
    end if;
    if category_score>0 then
      reason_list:=reason_list||jsonb_build_array(jsonb_build_object('code','category','label','Kategori eşleşiyor','points',category_score));
    end if;
  else
    category_score:=5;
  end if;

  if nullif(trim(coalesce(s.city,'')),'') is not null then
    if lower(p.city)=lower(trim(s.city)) then city_score:=10; end if;
    if city_score>0 then
      reason_list:=reason_list||jsonb_build_array(jsonb_build_object('code','city','label','Şehir eşleşiyor','points',city_score));
    end if;
  else
    city_score:=5;
  end if;

  return query select least(filter_score+query_score+category_score+city_score,100),reason_list;
end $$;

create or replace function public.match_market_post_to_saved_searches(p_post uuid)
returns integer
language plpgsql security definer set search_path=public
as $$
declare
  p public.market_posts;
  s public.saved_searches;
  score integer;
  why jsonb;
  match_id uuid;
  inserted_count integer:=0;
begin
  select * into p from public.market_posts where id=p_post and status='active';
  if p.id is null then return 0; end if;

  for s in
    select *
    from public.saved_searches
    where is_active and company_id<>p.company_id
      and filter_type in ('all','demand','supply','goods','services')
  loop
    select e.match_score,e.reasons into score,why
    from public.evaluate_saved_search_match(s.id,p.id) e;

    if coalesce(score,0)>=s.min_match_score then
      insert into public.opportunity_alert_matches(saved_search_id,company_id,post_id,match_score,reasons)
      values(s.id,s.company_id,p.id,score,coalesce(why,'[]'::jsonb))
      on conflict(saved_search_id,post_id) do update set
        match_score=excluded.match_score,reasons=excluded.reasons
      returning id into match_id;

      if s.alert_frequency='instant' then
        insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
        select cm.user_id,'opportunity_alert',
          score||'% eşleşen yeni fırsat',
          '"'||s.name||'" kayıtlı aramanızla eşleşen yeni bir Ticaret kaydı bulundu: '||p.title,
          'market_post',p.id
        from public.company_members cm
        where cm.company_id=s.company_id
          and exists(select 1 from public.notification_preferences np where np.user_id=cm.user_id and np.in_app)
          and not exists(
            select 1 from public.notifications n
            where n.user_id=cm.user_id and n.type='opportunity_alert'
              and n.entity_type='market_post' and n.entity_id=p.id
              and n.created_at>=clock_timestamp()-interval '30 days'
          );
        update public.opportunity_alert_matches set notified_at=clock_timestamp() where id=match_id;
      end if;

      inserted_count:=inserted_count+1;
    end if;
  end loop;

  return inserted_count;
end $$;

create or replace function public.trigger_market_saved_search_alerts()
returns trigger
language plpgsql security definer set search_path=public
as $$
begin
  if new.status='active' and (tg_op='INSERT' or old.status is distinct from new.status) then
    perform public.match_market_post_to_saved_searches(new.id);
  end if;
  return new;
end $$;

drop trigger if exists trg_market_saved_search_alerts on public.market_posts;
create trigger trg_market_saved_search_alerts
after insert or update of status on public.market_posts
for each row execute function public.trigger_market_saved_search_alerts();

create or replace function public.create_saved_search_v2(
  p_name text,p_query text,p_filter_type text,p_category text,p_city text,
  p_alert_frequency text,p_min_match_score integer
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare c uuid; v uuid; p record; score integer; why jsonb;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and role in ('customer','provider') and is_active)
  then raise exception 'company account required'; end if;
  select company_id into c from public.company_members where user_id=auth.uid() limit 1;
  if c is null then raise exception 'company required'; end if;

  if p_name is null or char_length(trim(p_name)) not between 2 and 120
    or char_length(coalesce(p_query,''))>300
    or p_filter_type not in ('all','demand','supply','goods','services','servis','kirala','devir')
    or char_length(coalesce(p_category,''))>120
    or char_length(coalesce(p_city,''))>100
    or p_alert_frequency not in ('instant','daily','weekly')
    or p_min_match_score not between 40 and 95
  then raise exception 'invalid saved search'; end if;

  insert into public.saved_searches(
    company_id,created_by,name,query_text,filter_type,category,city,alert_frequency,min_match_score
  ) values(
    c,auth.uid(),trim(p_name),nullif(trim(coalesce(p_query,'')),''),
    p_filter_type,nullif(trim(coalesce(p_category,'')),''),
    nullif(trim(coalesce(p_city,'')),''),
    p_alert_frequency,p_min_match_score
  ) returning id into v;

  -- Backfill only recent active opportunities to avoid historical notification floods.
  if p_filter_type in ('all','demand','supply','goods','services') then
    for p in
      select id from public.market_posts
      where status='active' and company_id<>c
        and published_at>=clock_timestamp()-interval '30 days'
      order by published_at desc limit 250
    loop
      select e.match_score,e.reasons into score,why from public.evaluate_saved_search_match(v,p.id) e;
      if coalesce(score,0)>=p_min_match_score then
        insert into public.opportunity_alert_matches(saved_search_id,company_id,post_id,match_score,reasons)
        values(v,c,p.id,score,coalesce(why,'[]'::jsonb))
        on conflict(saved_search_id,post_id) do nothing;
      end if;
    end loop;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'saved_search_created','saved_search',v,jsonb_build_object(
    'filter_type',p_filter_type,'alert_frequency',p_alert_frequency,'min_match_score',p_min_match_score
  ));
  return v;
end $$;

create or replace function public.update_saved_search_alert_settings(
  p_search uuid,p_alert_frequency text,p_min_match_score integer
) returns void
language plpgsql security definer set search_path=public
as $$
begin
  if p_alert_frequency not in ('instant','daily','weekly') or p_min_match_score not between 40 and 95
  then raise exception 'invalid alert settings'; end if;
  update public.saved_searches
  set alert_frequency=p_alert_frequency,min_match_score=p_min_match_score,updated_at=clock_timestamp()
  where id=p_search and public.is_company_member(company_id);
  if not found then raise exception 'not authorized'; end if;
end $$;

create or replace function public.dispatch_opportunity_alert_digests(p_frequency text)
returns integer
language plpgsql security definer set search_path=public
as $$
declare
  s public.saved_searches;
  pending_count integer;
  top_match public.opportunity_alert_matches;
  delivered integer:=0;
  due boolean;
begin
  if p_frequency not in ('daily','weekly') then raise exception 'invalid frequency'; end if;

  for s in
    select * from public.saved_searches
    where is_active and alert_frequency=p_frequency
  loop
    due:=case
      when p_frequency='daily' then s.last_digest_at is null or s.last_digest_at<=clock_timestamp()-interval '23 hours'
      else s.last_digest_at is null or s.last_digest_at<=clock_timestamp()-interval '6 days 23 hours'
    end;
    if not due then continue; end if;

    select count(*)::integer into pending_count
    from public.opportunity_alert_matches m
    where m.saved_search_id=s.id and m.digest_delivered_at is null;

    if pending_count>0 then
      select * into top_match
      from public.opportunity_alert_matches m
      where m.saved_search_id=s.id and m.digest_delivered_at is null
      order by m.match_score desc,m.created_at desc limit 1;

      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      select cm.user_id,'opportunity_alert_digest',
        pending_count||' yeni fırsat eşleşmesi',
        '"'||s.name||'" kayıtlı aramanız için '||pending_count||' yeni eşleşme var. En güçlü eşleşme: %'||top_match.match_score||'.',
        'market_post',top_match.post_id
      from public.company_members cm
      where cm.company_id=s.company_id
        and exists(select 1 from public.notification_preferences np where np.user_id=cm.user_id and np.in_app);

      update public.opportunity_alert_matches
      set digest_delivered_at=clock_timestamp()
      where saved_search_id=s.id and digest_delivered_at is null;

      delivered:=delivered+1;
    end if;

    update public.saved_searches set last_digest_at=clock_timestamp() where id=s.id;
  end loop;

  return delivered;
end $$;

-- Schedule digest dispatcher where Supabase pg_cron is available.
do $do$
begin
  if exists(select 1 from pg_namespace where nspname='cron') then
    begin
      execute $q$select cron.schedule(
        'weondu-opportunity-alert-daily',
        '15 6 * * *',
        'select public.dispatch_opportunity_alert_digests(''daily'');'
      )$q$;
    exception when others then null;
    end;
    begin
      execute $q$select cron.schedule(
        'weondu-opportunity-alert-weekly',
        '30 6 * * 1',
        'select public.dispatch_opportunity_alert_digests(''weekly'');'
      )$q$;
    exception when others then null;
    end;
  end if;
end
$do$;

revoke execute on function public.saved_search_filter_matches(text,text),
  public.evaluate_saved_search_match(uuid,uuid),
  public.match_market_post_to_saved_searches(uuid),
  public.create_saved_search_v2(text,text,text,text,text,text,integer),
  public.update_saved_search_alert_settings(uuid,text,integer),
  public.dispatch_opportunity_alert_digests(text)
from public,anon;

grant execute on function public.evaluate_saved_search_match(uuid,uuid),
  public.create_saved_search_v2(text,text,text,text,text,text,integer),
  public.update_saved_search_alert_settings(uuid,text,integer)
to authenticated;

commit;
