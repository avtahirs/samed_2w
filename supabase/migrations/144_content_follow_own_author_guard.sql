-- WEONDU Akış — follow UX hardening for own authors
begin;

create or replace function public.toggle_content_follow(p_post uuid)
returns boolean
language plpgsql
security definer
set search_path=public
as $$
declare
  v_kind text;
  v_company uuid;
  v_user uuid;
begin
  if not public.is_active_user() then raise exception 'active account required'; end if;

  select author_kind,company_id,author_user_id
  into v_kind,v_company,v_user
  from public.content_posts
  where id=p_post and status='published';

  if v_kind is null then raise exception 'post not available'; end if;

  if v_kind='company' then
    if exists(
      select 1 from public.company_members cm
      where cm.user_id=auth.uid() and cm.company_id=v_company
    ) then return false; end if;

    delete from public.content_follows
    where follower_user_id=auth.uid()
      and target_company_id=v_company;
    if found then return false; end if;

    insert into public.content_follows(follower_user_id,target_author_kind,target_company_id)
    values(auth.uid(),'company',v_company);
    return true;
  end if;

  if v_user=auth.uid() then return false; end if;

  delete from public.content_follows
  where follower_user_id=auth.uid()
    and target_user_id=v_user;
  if found then return false; end if;

  insert into public.content_follows(follower_user_id,target_author_kind,target_user_id)
  values(auth.uid(),'professional',v_user);
  return true;
end
$$;

revoke execute on function public.toggle_content_follow(uuid) from public,anon;
grant execute on function public.toggle_content_follow(uuid) to authenticated;

commit;
