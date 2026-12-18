-- WEONDU production security hardening: revoke legacy authenticated RPC surface
begin;

revoke execute on function public.create_company_for_current_user(text,text) from authenticated;
revoke execute on function public.create_content_post(text,text,text,uuid,uuid) from authenticated;
revoke execute on function public.create_content_post_v2(text,text,text,uuid,uuid,text,text) from authenticated;
revoke execute on function public.create_job_posting(text,text,text,text,text,text,text,text,date) from authenticated;
revoke execute on function public.create_market_post(text,text,text,text,numeric,text,text,date,date) from authenticated;
revoke execute on function public.create_market_post_v2(text,text,text,text,numeric,text,text,date,date,text,text) from authenticated;
revoke execute on function public.create_market_post_v3(text,text,text,text,numeric,text,text,date,date,text[],text[]) from authenticated;
revoke execute on function public.create_repair_request(text,text,text,text,text,text,public.urgency_level,text,numeric) from authenticated;
revoke execute on function public.update_account_settings(text,text,text,text,text,text) from authenticated;
revoke execute on function public.work_job_applicants(uuid) from authenticated;

commit;
