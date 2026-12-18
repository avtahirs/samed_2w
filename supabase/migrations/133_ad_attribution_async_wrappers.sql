begin;

create or replace function public.record_attributed_ad_conversion(
  p_event_type text,p_subject_type text,p_subject_id uuid,p_reference_id text
) returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  job_id uuid;
begin
  if auth.uid() is null or p_subject_id is null then return false; end if;

  job_id:=public.enqueue_system_job(
    'ad.attribution.direct',
    jsonb_build_object(
      'event_type',p_event_type,
      'subject_type',p_subject_type,
      'subject_id',p_subject_id,
      'reference_id',p_reference_id
    ),
    'ad-direct:'||p_event_type||':'||coalesce(p_reference_id,p_subject_id::text),
    null,
    5
  );

  return job_id is not null;
exception when others then
  return false;
end $$;

create or replace function public.record_market_response_ad_accept(p_response uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  job_id uuid;
begin
  if auth.uid() is null then return false; end if;

  job_id:=public.enqueue_system_job(
    'ad.attribution.market_accept',
    jsonb_build_object('response_id',p_response),
    'ad-market-accept:'||p_response::text,
    null,
    5
  );

  return job_id is not null;
exception when others then
  return false;
end $$;

create or replace function public.record_market_transaction_ad_conversion(p_post uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  job_id uuid;
begin
  if auth.uid() is null then return false; end if;

  job_id:=public.enqueue_system_job(
    'ad.attribution.market_transaction',
    jsonb_build_object('post_id',p_post),
    'ad-market-transaction:'||p_post::text,
    null,
    5
  );

  return job_id is not null;
exception when others then
  return false;
end $$;

create or replace function public.record_job_application_ad_accept(p_application uuid)
returns boolean
language plpgsql security definer
set search_path=public
as $$
declare
  job_id uuid;
begin
  if auth.uid() is null then return false; end if;

  job_id:=public.enqueue_system_job(
    'ad.attribution.work_accept',
    jsonb_build_object('application_id',p_application),
    'ad-work-accept:'||p_application::text,
    null,
    5
  );

  return job_id is not null;
exception when others then
  return false;
end $$;

commit;
