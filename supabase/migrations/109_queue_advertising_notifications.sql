begin;

create or replace function public.admin_review_ad_campaign(p_campaign uuid,p_decision text,p_note text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare c public.ad_campaigns;
begin
  if not public.platform_has_permission('advertising.manage') then raise exception 'not authorized'; end if;
  if p_decision not in ('approve','reject') or char_length(coalesce(p_note,''))>2000 then raise exception 'invalid review'; end if;

  select * into c from public.ad_campaigns where id=p_campaign for update;
  if c.id is null or c.status<>'pending_review' or c.review_status<>'pending'
  then raise exception 'campaign not awaiting review'; end if;

  if p_decision='reject' then
    update public.ad_campaigns
    set status='rejected',review_status='rejected',review_note=nullif(trim(coalesce(p_note,'')),''),
      reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=c.id;
  else
    update public.ad_campaigns
    set status='draft',review_status='approved',review_note=nullif(trim(coalesce(p_note,'')),''),
      reviewed_by=auth.uid(),reviewed_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=c.id;
    perform public.ad_fund_campaign(c.id);
  end if;

  perform public.enqueue_notification_job(
    c.created_by,
    'advertising_review',
    case when p_decision='approve' then 'Reklam kampanyanız onaylandı' else 'Reklam kampanyanız onaylanmadı' end,
    case when p_decision='approve' then c.name||' yayına alındı.' else c.name||' için yönetim incelemesi tamamlandı.' end,
    'ad_campaign',
    c.id,
    'ad-review:'||c.id::text||':'||p_decision
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'ad_campaign_reviewed','ad_campaign',c.id,
    jsonb_build_object('decision',p_decision,'note',p_note,'notification_mode','queued'));
end $$;

commit;
