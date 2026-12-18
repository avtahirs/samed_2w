begin;

drop policy if exists market_posts_read on public.market_posts;
create policy market_posts_read on public.market_posts
for select to authenticated using(
  public.is_active_user() and (
    status='active'
    or public.is_admin()
    or public.is_company_member(company_id)
    or exists(
      select 1 from public.market_responses r
      where r.post_id=id and public.is_company_member(r.company_id)
    )
  )
);

commit;
