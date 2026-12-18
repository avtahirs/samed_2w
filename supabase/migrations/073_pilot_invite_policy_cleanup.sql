begin;

drop policy if exists pilot_invites_no_direct_access on public.pilot_invites;

-- Direct writes remain impossible because authenticated only has SELECT on this table.
revoke insert,update,delete,truncate,references,trigger on public.pilot_invites from authenticated,anon;

commit;
