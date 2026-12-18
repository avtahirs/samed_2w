begin;

create or replace function public.admin_reporting_snapshot(p_period text)
returns jsonb
language plpgsql stable security definer
set search_path=public
as $$
declare
  period_start timestamptz;
  period_end timestamptz;
  result_value jsonb;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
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
    'subscription_events',(select count(*) from public.billing_subscription_events where occurred_at>=period_start and occurred_at<period_end and event_type<>'baseline' and plan_code<>'early_access'),
    'subscription_payments',(select count(*) from public.platform_revenue_events where occurred_at>=period_start and occurred_at<period_end and revenue_type='subscription'),
    'active_paid_subscriptions',(select count(*) from public.company_billing_accounts where status='active' and plan_code in ('business_access','unlimited_digital')),
    'credits_purchased',coalesce((select sum(delta_credits) from public.company_credit_ledger where created_at>=period_start and created_at<period_end and reason_code='purchase' and delta_credits>0),0),
    'credits_granted',coalesce((select sum(delta_credits) from public.company_credit_ledger where created_at>=period_start and created_at<period_end and reason_code in ('grant','adjustment') and delta_credits>0),0),
    'credits_spent',coalesce((select sum(charged_credits) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),0),
    'nominal_credits',coalesce((select sum(nominal_credits) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),0),
    'usage_events',(select count(*) from public.company_credit_usage_events where created_at>=period_start and created_at<period_end),
    'revenue_events',(select count(*) from public.platform_revenue_events where occurred_at>=period_start and occurred_at<period_end),
    'revenue_by_currency',coalesce((
      select jsonb_agg(jsonb_build_object('currency',currency,'amount',amount) order by currency)
      from (
        select currency,round(sum(amount),2) amount
        from public.platform_revenue_events
        where occurred_at>=period_start and occurred_at<period_end
        group by currency
      ) x
    ),'[]'::jsonb),
    'revenue_by_type',coalesce((
      select jsonb_agg(jsonb_build_object('type',revenue_type,'currency',currency,'amount',amount) order by revenue_type,currency)
      from (
        select revenue_type,currency,round(sum(amount),2) amount
        from public.platform_revenue_events
        where occurred_at>=period_start and occurred_at<period_end
        group by revenue_type,currency
      ) x
    ),'[]'::jsonb)
  ) into result_value;

  return result_value;
end $$;

revoke execute on function public.admin_reporting_snapshot(text) from public,anon,authenticated;
grant execute on function public.admin_reporting_snapshot(text) to authenticated;

commit;
