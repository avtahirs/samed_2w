begin;

create or replace function public.admin_record_other_revenue(
  p_company uuid,
  p_type text,
  p_amount numeric,
  p_currency text,
  p_note text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare revenue_id uuid;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  if p_type not in ('advertising','service','partnership','other','refund')
     or p_amount=0 or abs(p_amount)>=1000000000000
     or (p_type='refund' and p_amount>=0)
     or (p_type<>'refund' and p_amount<=0)
     or upper(trim(coalesce(p_currency,''))) !~ '^[A-Z]{3}$'
     or char_length(trim(coalesce(p_note,''))) not between 3 and 1000
  then raise exception 'invalid revenue event'; end if;
  if p_company is not null and not exists(select 1 from public.companies where id=p_company)
  then raise exception 'company not available'; end if;

  insert into public.platform_revenue_events(
    company_id,revenue_type,amount,currency,description,recorded_by,occurred_at
  ) values(
    p_company,p_type,p_amount,upper(trim(p_currency)),trim(p_note),auth.uid(),clock_timestamp()
  ) returning id into revenue_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'other_revenue_recorded','platform_revenue',revenue_id,jsonb_build_object(
    'company_id',p_company,'type',p_type,'amount',p_amount,'currency',upper(trim(p_currency))
  ));

  return revenue_id;
end $$;

revoke execute on function public.admin_record_other_revenue(uuid,text,numeric,text,text)
from public,anon,authenticated;
grant execute on function public.admin_record_other_revenue(uuid,text,numeric,text,text)
to authenticated;

commit;
