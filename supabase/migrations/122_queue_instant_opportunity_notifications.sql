begin;

create or replace function public.match_market_post_to_saved_searches(p_post uuid)
returns integer
language plpgsql security definer
set search_path=public
as $$
declare
  p public.market_posts;
  s public.saved_searches;
  score integer;
  why jsonb;
  match_id uuid;
  inserted_count integer:=0;
  member_row record;
begin
  select * into p from public.market_posts where id=p_post and status='active';
  if p.id is null then return 0; end if;

  for s in
    select *
    from public.saved_searches
    where is_active
      and company_id<>p.company_id
      and filter_type in ('all','demand','supply','goods','services')
  loop
    select e.match_score,e.reasons into score,why
    from public.evaluate_saved_search_match(s.id,p.id) e;

    if coalesce(score,0)>=s.min_match_score then
      insert into public.opportunity_alert_matches(
        saved_search_id,company_id,post_id,match_score,reasons
      )
      values(s.id,s.company_id,p.id,score,coalesce(why,'[]'::jsonb))
      on conflict(saved_search_id,post_id) do update
      set match_score=excluded.match_score,reasons=excluded.reasons
      returning id into match_id;

      if s.alert_frequency='instant' then
        for member_row in
          select cm.user_id
          from public.company_members cm
          where cm.company_id=s.company_id
            and exists(
              select 1
              from public.notification_preferences np
              where np.user_id=cm.user_id and np.in_app
            )
            and not exists(
              select 1
              from public.notifications n
              where n.user_id=cm.user_id
                and n.type='opportunity_alert'
                and n.entity_type='market_post'
                and n.entity_id=p.id
                and n.created_at>=clock_timestamp()-interval '30 days'
            )
        loop
          perform public.enqueue_internal_system_job(
            'notification.create',
            jsonb_build_object(
              'user_id',member_row.user_id,
              'type','opportunity_alert',
              'title',score||'% eşleşen yeni fırsat',
              'body','"'||s.name||'" kayıtlı aramanızla eşleşen yeni bir Ticaret kaydı bulundu: '||p.title,
              'entity_type','market_post',
              'entity_id',p.id
            ),
            'opportunity-alert:'||s.id::text||':'||p.id::text||':'||member_row.user_id::text,
            p.created_by,
            s.company_id,
            5
          );
        end loop;

        update public.opportunity_alert_matches
        set notified_at=clock_timestamp()
        where id=match_id;
      end if;

      inserted_count:=inserted_count+1;
    end if;
  end loop;

  return inserted_count;
end $$;

commit;
