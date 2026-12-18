begin;

-- Advertising remains delegable operationally, while pricing, Credit issuance and owner governance
-- preserve the Platform Owner confidentiality + AAL2 boundary established in migrations 090-091.

update public.platform_admin_members m
set permissions=coalesce((
  select array_agg(x order by x)
  from unnest(coalesce(m.permissions,'{}'::text[])) x
  where x=any(array[
    'dashboard.view',
    'approvals.view','approvals.manage',
    'users.view','users.manage',
    'compliance.view','compliance.manage',
    'messages.view','messages.reply',
    'trade.view','trade.manage',
    'advertising.view','advertising.manage'
  ])
),'{}'::text[]),
active=case
  when cardinality(coalesce((
    select array_agg(x)
    from unnest(coalesce(m.permissions,'{}'::text[])) x
    where x=any(array[
      'dashboard.view',
      'approvals.view','approvals.manage',
      'users.view','users.manage',
      'compliance.view','compliance.manage',
      'messages.view','messages.reply',
      'trade.view','trade.manage',
      'advertising.view','advertising.manage'
    ])
  ),'{}'::text[]))=0 then false
  else m.active
end,
updated_at=clock_timestamp();

create or replace function public.owner_set_platform_admin_access(
  p_user uuid,p_permissions text[],p_active boolean,p_expires_at timestamptz,p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  allowed constant text[]:=array[
    'dashboard.view',
    'approvals.view','approvals.manage',
    'users.view','users.manage',
    'compliance.view','compliance.manage',
    'messages.view','messages.reply',
    'trade.view','trade.manage',
    'advertising.view','advertising.manage'
  ];
  old_row public.platform_admin_members;
begin
  if not public.platform_owner() or coalesce(auth.jwt()->>'aal','')<>'aal2'
  then raise exception 'owner access required'; end if;

  if p_user=auth.uid() then raise exception 'owner access cannot be delegated to self'; end if;
  if not exists(select 1 from public.profiles where id=p_user and is_active)
  then raise exception 'active user required'; end if;

  if p_active and cardinality(coalesce(p_permissions,'{}'::text[]))<1
  then raise exception 'at least one permission required'; end if;

  if exists(
    select 1 from unnest(coalesce(p_permissions,'{}'::text[])) x
    where not (x=any(allowed))
  ) then raise exception 'invalid platform permission'; end if;

  if p_expires_at is not null and p_expires_at<=clock_timestamp() and p_active
  then raise exception 'active access expiry must be in the future'; end if;

  if char_length(coalesce(p_note,''))>1000 then raise exception 'note too long'; end if;

  select * into old_row from public.platform_admin_members where user_id=p_user;

  insert into public.platform_admin_members(user_id,permissions,active,expires_at,note,assigned_by,updated_at)
  values(
    p_user,
    array(select distinct x from unnest(coalesce(p_permissions,'{}'::text[])) x order by x),
    p_active,p_expires_at,nullif(trim(coalesce(p_note,'')),''),
    auth.uid(),clock_timestamp()
  )
  on conflict(user_id) do update set
    permissions=excluded.permissions,active=excluded.active,expires_at=excluded.expires_at,
    note=excluded.note,assigned_by=auth.uid(),updated_at=clock_timestamp();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'platform_admin_access_updated','profile',p_user,jsonb_build_object(
    'old_permissions',coalesce(to_jsonb(old_row.permissions),'[]'::jsonb),
    'new_permissions',to_jsonb(coalesce(p_permissions,'{}'::text[])),
    'old_active',old_row.active,'new_active',p_active,
    'old_expires_at',old_row.expires_at,'new_expires_at',p_expires_at
  ));
end $$;

create or replace function public.admin_update_advertising_settings(
  p_mode text,p_sponsored_share integer,p_frequency_cap integer,p_review_threshold integer,
  p_quality_floor integer,p_attribution_days integer,p_max_active integer
) returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.platform_owner() or coalesce(auth.jwt()->>'aal','')<>'aal2'
  then raise exception 'owner access required'; end if;
  if p_mode not in ('preview','commercial') or p_sponsored_share not between 1 and 30
     or p_frequency_cap not between 1 and 20 or p_review_threshold not between 1 and 10000000
     or p_quality_floor not between 0 and 100 or p_attribution_days not between 1 and 90
     or p_max_active not between 1 and 100 then raise exception 'invalid advertising settings'; end if;
  update public.advertising_settings set
    mode=p_mode,sponsored_share_percent=p_sponsored_share,frequency_cap_daily=p_frequency_cap,
    review_budget_threshold_credits=p_review_threshold,quality_floor=p_quality_floor,
    attribution_days=p_attribution_days,max_active_campaigns_per_owner=p_max_active,
    updated_at=clock_timestamp(),updated_by=auth.uid()
  where id=1;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'advertising_settings_updated','advertising_settings',null,jsonb_build_object(
    'mode',p_mode,'sponsored_share_percent',p_sponsored_share,'frequency_cap_daily',p_frequency_cap,
    'review_threshold',p_review_threshold,'quality_floor',p_quality_floor));
end $$;

create or replace function public.admin_update_advertising_product(
  p_code text,p_base_credits integer,p_min_budget integer,p_max_budget integer,
  p_min_days integer,p_max_days integer,p_requires_review boolean,p_is_active boolean
) returns void
language plpgsql security definer set search_path=public
as $$
begin
  if not public.platform_owner() or coalesce(auth.jwt()->>'aal','')<>'aal2'
  then raise exception 'owner access required'; end if;
  update public.advertising_products set
    base_credits=p_base_credits,min_budget_credits=p_min_budget,max_budget_credits=p_max_budget,
    min_days=p_min_days,max_days=p_max_days,requires_review=p_requires_review,is_active=p_is_active,
    updated_at=clock_timestamp()
  where code=p_code and p_base_credits between 1 and 1000000
    and p_min_budget between 1 and p_max_budget and p_max_budget<=10000000
    and p_min_days between 1 and p_max_days and p_max_days<=365;
  if not found then raise exception 'invalid advertising product update'; end if;
end $$;

create or replace function public.admin_record_personal_credit_purchase(
  p_user uuid,p_credits integer,p_amount numeric,p_currency text,p_note text
) returns uuid
language plpgsql security definer set search_path=public
as $$
declare new_balance integer; revenue_id uuid;
begin
  if not public.platform_owner() or coalesce(auth.jwt()->>'aal','')<>'aal2'
  then raise exception 'owner access required'; end if;
  if p_credits not between 1 and 10000000 or p_amount<=0 or p_amount>=1000000000000
     or upper(trim(coalesce(p_currency,''))) !~ '^[A-Z]{3}$' or char_length(coalesce(p_note,''))>1000
  then raise exception 'invalid personal credit purchase'; end if;
  if not exists(select 1 from public.profiles p where p.id=p_user and p.is_active)
  then raise exception 'active user required'; end if;

  insert into public.personal_credit_wallets(user_id,balance_credits)
  values(p_user,p_credits)
  on conflict(user_id) do update
    set balance_credits=personal_credit_wallets.balance_credits+p_credits,updated_at=clock_timestamp()
  returning balance_credits into new_balance;

  insert into public.personal_credit_ledger(user_id,delta_credits,balance_after,reason_code,reference_type,note)
  values(p_user,p_credits,new_balance,'purchase','credit_purchase',nullif(trim(coalesce(p_note,'')),''));

  insert into public.platform_revenue_events(
    company_id,user_id,revenue_type,amount,currency,description,recorded_by,occurred_at
  ) values(
    null,p_user,'credit_purchase',p_amount,upper(trim(p_currency)),
    coalesce(nullif(trim(coalesce(p_note,'')),''),'Kişisel WEONDU Credit satışı'),auth.uid(),clock_timestamp()
  ) returning id into revenue_id;
  return revenue_id;
end $$;

-- Public professional pages exist only for the profile owner or while a live profile campaign is active.
create or replace function public.public_professional_profile(p_user uuid)
returns table(
  user_id uuid,full_name text,headline text,city text,country text,summary text,skills text[],
  experience_years integer,open_to_work boolean,remote_ok boolean,portfolio_url text,linkedin_url text
)
language sql stable security definer set search_path=public
as $$
  select pp.user_id,p.full_name,pp.headline,pp.city,pp.country,pp.summary,pp.skills,
    pp.experience_years,pp.open_to_work,pp.remote_ok,pp.portfolio_url,pp.linkedin_url
  from public.professional_profiles pp
  join public.profiles p on p.id=pp.user_id and p.is_active
  where pp.user_id=p_user
    and (
      auth.uid()=pp.user_id
      or exists(
        select 1 from public.ad_campaigns c
        where c.owner_kind='person' and c.owner_user_id=pp.user_id
          and c.subject_type='professional_profile' and c.subject_id=pp.user_id
          and c.status='active' and c.starts_at<=clock_timestamp() and c.ends_at>clock_timestamp()
      )
    )
$$;

commit;
