-- A failed/conditional test closes that test cycle. A new result requires a repair revision.
begin;
create or replace function public.add_test_report(p_request uuid,p_result text,p_minutes int,p_details text) returns uuid
language plpgsql security definer set search_path=public as $$
declare j uuid; v uuid; revision integer; latest public.test_reports;
begin
 if not (public.operates_request(p_request) or public.is_admin()) then raise exception 'not authorized'; end if;
 perform 1 from public.repair_requests where id=p_request and status='testing' for update;
 if not found then raise exception 'testing stage required'; end if;
 if p_result is null or p_result not in ('pass','fail','conditional') or p_minutes is null or p_minutes not between 0 and 100000
 or p_details is null or length(trim(p_details)) not between 5 and 8000 then raise exception 'invalid test report'; end if;
 select id,work_revision into j,revision from public.repair_jobs where request_id=p_request;
 if j is null then raise exception 'job required'; end if;
 select * into latest from public.test_reports where job_id=j order by report_sequence desc limit 1;
 if latest.id is not null and latest.work_revision=revision and latest.result in ('fail','conditional') then
  raise exception 'repair revision required before another test';
 end if;
 insert into public.test_reports(job_id,result,test_duration_minutes,details,work_revision)
 values(j,p_result,p_minutes,jsonb_build_object('summary',trim(p_details)),revision) returning id into v;
 update public.repair_jobs set conditional_test_approved_id=null,conditional_test_approved_at=null where id=j;
 return v;
end $$;
revoke execute on function public.add_test_report(uuid,text,int,text) from public,anon;
grant execute on function public.add_test_report(uuid,text,int,text) to authenticated;
commit;
