begin;

revoke execute on function public.admin_queue_snapshot()
from public,anon,authenticated;
grant execute on function public.admin_queue_snapshot()
to authenticated;

revoke execute on function public.enqueue_opportunity_alert_digest(text)
from public,anon,authenticated;

revoke execute on function public.process_opportunity_alert_digest(text)
from public,anon,authenticated;

commit;
