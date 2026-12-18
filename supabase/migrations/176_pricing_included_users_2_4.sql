-- Approved WEONDU package seat counts.
-- Business Access: 2 users. Unlimited Digital: 4 users.

alter table public.billing_settings
  alter column business_included_users set default 2,
  alter column unlimited_included_users set default 4;

update public.billing_settings
set business_included_users=2,
    unlimited_included_users=4,
    updated_at=clock_timestamp()
where id=1;
