begin;

create unique index if not exists payment_orders_one_zero_person_uidx
  on public.payment_orders(user_id)
  where owner_kind='person' and status='completed_zero';

create unique index if not exists payment_orders_one_zero_company_uidx
  on public.payment_orders(company_id)
  where owner_kind='company' and status='completed_zero';

drop policy if exists billing_profiles_read on public.billing_profiles;
create policy billing_profiles_read on public.billing_profiles
for select to authenticated using(
  (owner_kind='person' and user_id=auth.uid())
  or
  (
    owner_kind='company'
    and (
      public.company_user_has_permission(company_id,auth.uid(),'billing.view')
      or public.company_user_has_permission(company_id,auth.uid(),'billing.manage')
    )
  )
  or public.platform_owner()
);

drop policy if exists payment_orders_read on public.payment_orders;
create policy payment_orders_read on public.payment_orders
for select to authenticated using(
  (owner_kind='person' and user_id=auth.uid())
  or
  (
    owner_kind='company'
    and (
      public.company_user_has_permission(company_id,auth.uid(),'billing.view')
      or public.company_user_has_permission(company_id,auth.uid(),'billing.manage')
    )
  )
  or public.platform_owner()
);

drop policy if exists billing_documents_read on public.billing_documents;
create policy billing_documents_read on public.billing_documents
for select to authenticated using(
  exists(
    select 1
    from public.payment_orders o
    where o.id=payment_order_id
      and (
        (o.owner_kind='person' and o.user_id=auth.uid())
        or
        (
          o.owner_kind='company'
          and (
            public.company_user_has_permission(o.company_id,auth.uid(),'billing.view')
            or public.company_user_has_permission(o.company_id,auth.uid(),'billing.manage')
          )
        )
        or public.platform_owner()
      )
  )
);

commit;
