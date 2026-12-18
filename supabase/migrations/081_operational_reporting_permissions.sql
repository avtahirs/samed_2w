begin;

create or replace function public.admin_operational_reporting_snapshot(p_period text)
returns jsonb
language plpgsql stable security definer
set search_path=public
as $$
declare
  period_start timestamptz;
  period_end timestamptz;
  result_value jsonb;
begin
  if not public.platform_has_permission('reports.view') then raise exception 'not authorized'; end if;
  if p_period not in ('day','month') then raise exception 'invalid report period'; end if;

  if p_period='day' then
    period_start:=date_trunc('day',clock_timestamp() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul';
    period_end:=period_start+interval '1 day';
  else
    period_start:=date_trunc('month',clock_timestamp() at time zone 'Europe/Istanbul') at time zone 'Europe/Istanbul';
    period_end:=period_start+interval '1 month';
  end if;

  select jsonb_build_object(
    'period',p_period,
    'period_start',period_start,
    'period_end',period_end,
    'new_users',(select count(*) from public.profiles where created_at>=period_start and created_at<period_end),
    'new_companies',(select count(*) from public.companies where created_at>=period_start and created_at<period_end),
    'credits_spent',coalesce((select sum(charged_credits) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),0),
    'nominal_credits',coalesce((select sum(nominal_credits) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),0),
    'usage_events',(select count(*) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end)
  ) into result_value;

  return result_value;
end $$;

revoke execute on function public.admin_operational_reporting_snapshot(text) from public,anon,authenticated;
grant execute on function public.admin_operational_reporting_snapshot(text) to authenticated;

commit;
