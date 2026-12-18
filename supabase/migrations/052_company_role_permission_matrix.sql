begin;

-- WEONDU Company Role & Permission Matrix
-- Keeps legacy company_members.member_role for base membership/admin semantics.
-- Adds functional business roles and granular permissions as a second layer.

create table if not exists public.company_function_roles(
  code text primary key,
  name text not null,
  description text not null,
  sort_order integer not null,
  is_system boolean not null default true,
  constraint company_function_role_code check(code ~ '^[a-z0-9_]{2,60}$'),
  constraint company_function_role_name check(char_length(name) between 2 and 100),
  constraint company_function_role_description check(char_length(description) between 5 and 500)
);

create table if not exists public.company_permissions(
  code text primary key,
  name text not null,
  description text not null,
  group_code text not null,
  sort_order integer not null,
  constraint company_permission_code check(code ~ '^[a-z0-9_.]{3,80}$'),
  constraint company_permission_group check(group_code in ('company','trade','transaction','approval','compliance','finance')),
  constraint company_permission_name check(char_length(name) between 2 and 120),
  constraint company_permission_description check(char_length(description) between 5 and 500)
);

create table if not exists public.company_function_role_permissions(
  role_code text not null references public.company_function_roles(code) on delete cascade,
  permission_code text not null references public.company_permissions(code) on delete cascade,
  primary key(role_code,permission_code)
);

create table if not exists public.company_member_function_roles(
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role_code text not null references public.company_function_roles(code) on delete restrict,
  assigned_by uuid not null references public.profiles(id),
  assigned_at timestamptz not null default now(),
  primary key(company_id,user_id,role_code),
  foreign key(company_id,user_id) references public.company_members(company_id,user_id) on delete cascade
);

create index if not exists company_member_function_roles_user_idx
  on public.company_member_function_roles(user_id,company_id,role_code);

create table if not exists public.company_member_invites(
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  target_user_id uuid not null references public.profiles(id) on delete cascade,
  email text not null,
  status text not null default 'pending',
  invited_by uuid not null references public.profiles(id),
  expires_at timestamptz not null default (now()+interval '7 days'),
  responded_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint company_member_invite_status check(status in ('pending','accepted','rejected','cancelled','expired')),
  constraint company_member_invite_email_len check(char_length(email) between 3 and 320)
);

create unique index if not exists company_member_invites_pending_unique
  on public.company_member_invites(company_id,target_user_id)
  where status='pending';
create index if not exists company_member_invites_target_idx
  on public.company_member_invites(target_user_id,status,expires_at);


insert into public.company_permissions(code,name,description,group_code,sort_order) values
  ('company.members_manage','Ekip ve Yetki Yönetimi','Şirket üyelerini ve fonksiyonel rollerini yönetebilir.','company',10),
  ('company.settings_manage','Şirket Ayarlarını Yönet','Şirket profil ve kurumsal ayarlarını değiştirebilir.','company',20),
  ('trade.create','Talep / Sunum Oluştur','Ticaret alanında talep ve sunum oluşturabilir.','trade',30),
  ('trade.respond','Teklif / Yanıt Ver','Fırsatlara teklif veya ilgi yanıtı verebilir.','trade',40),
  ('trade.accept','Teklif Kabul Et','Şirket adına teklif veya BAFO kabul edebilir.','trade',50),
  ('transaction.view','İşlem Odasını Gör','Şirketin katıldığı İşlem Odalarını görebilir.','transaction',60),
  ('transaction.operate','İşlem Operasyonu Yürüt','Belge, not ve operasyon adımlarını yürütebilir.','transaction',70),
  ('transaction.confirm','Dış Aşamayı Onayla','Şirket adına milestone / teslim / kapanış onayı verebilir.','transaction',80),
  ('transaction.dispute','Uyuşmazlık Aç / Yanıtla','İşlem uyuşmazlığı ve çözüm sürecini yürütebilir.','transaction',90),
  ('approval.manage','İç Onay Zinciri Yönet','Kurum içi onay zinciri oluşturabilir veya yeniden başlatabilir.','approval',100),
  ('approval.manager','Yönetici Onayı','Yönetici onay kademesine atanabilir.','approval',110),
  ('approval.budget','Bütçe Onayı','Bütçe sahibi onay kademesine atanabilir.','approval',120),
  ('approval.legal','Hukuk / Uyum Onayı','Hukuk veya uyum onay kademesine atanabilir.','approval',130),
  ('approval.final','Nihai Şirket Onayı','Nihai şirket onay kademesine atanabilir.','approval',140),
  ('compliance.view','Uyum Kayıtlarını Gör','Şirketin hassas uyum ve risk kayıtlarını görebilir.','compliance',150),
  ('finance.view','Finansal Koşulları Gör','Tutar, bütçe ve finansal işlem koşullarını görebilir.','finance',160)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,group_code=excluded.group_code,sort_order=excluded.sort_order;

insert into public.company_function_roles(code,name,description,sort_order,is_system) values
  ('manager','Yönetici','Şirket adına ticari ve operasyonel kararları koordine eder.',10,true),
  ('procurement','Satın Alma','Talep, tedarik, teklif ve satın alma akışlarını yürütür.',20,true),
  ('budget_owner','Bütçe Sahibi','Bütçe ve finansal kararları kontrol eder.',30,true),
  ('legal_compliance','Hukuk / Uyum','Hukuki ve uyum kontrollerini değerlendirir.',40,true),
  ('finance','Finans','Finansal koşulları ve işlem kayıtlarını izler.',50,true),
  ('operations','Operasyon','Teslim, belge ve işlem icrasını yürütür.',60,true),
  ('final_authority','Nihai Yetkili','Şirket adına nihai karar ve kapanış yetkisini kullanır.',70,true)
on conflict(code) do update set
  name=excluded.name,description=excluded.description,sort_order=excluded.sort_order;

insert into public.company_function_role_permissions(role_code,permission_code) values
  ('manager','trade.create'),('manager','trade.respond'),('manager','trade.accept'),
  ('manager','transaction.view'),('manager','transaction.operate'),('manager','transaction.confirm'),
  ('manager','transaction.dispute'),('manager','approval.manage'),('manager','approval.manager'),

  ('procurement','trade.create'),('procurement','trade.respond'),('procurement','trade.accept'),
  ('procurement','transaction.view'),('procurement','transaction.operate'),('procurement','transaction.confirm'),

  ('budget_owner','transaction.view'),('budget_owner','approval.budget'),('budget_owner','finance.view'),

  ('legal_compliance','transaction.view'),('legal_compliance','transaction.dispute'),
  ('legal_compliance','approval.legal'),('legal_compliance','compliance.view'),

  ('finance','transaction.view'),('finance','finance.view'),

  ('operations','transaction.view'),('operations','transaction.operate'),
  ('operations','transaction.confirm'),('operations','transaction.dispute'),

  ('final_authority','trade.accept'),('final_authority','transaction.view'),
  ('final_authority','transaction.confirm'),('final_authority','transaction.dispute'),
  ('final_authority','approval.final'),('final_authority','finance.view'),('final_authority','compliance.view')
on conflict do nothing;

-- Preserve the effective access that pre-matrix legacy members already had.
-- New invite acceptances start without functional roles until an admin assigns them.
insert into public.company_member_function_roles(company_id,user_id,role_code,assigned_by)
select cm.company_id,cm.user_id,r.role_code,cm.user_id
from public.company_members cm
cross join (values ('procurement'::text),('operations'::text)) r(role_code)
where cm.member_role='member'
on conflict(company_id,user_id,role_code) do nothing;

alter table public.company_function_roles enable row level security;
alter table public.company_permissions enable row level security;
alter table public.company_function_role_permissions enable row level security;
alter table public.company_member_function_roles enable row level security;
alter table public.company_member_invites enable row level security;

drop policy if exists company_function_roles_read on public.company_function_roles;
create policy company_function_roles_read on public.company_function_roles
for select to authenticated using(public.is_active_user());

drop policy if exists company_permissions_read on public.company_permissions;
create policy company_permissions_read on public.company_permissions
for select to authenticated using(public.is_active_user());

drop policy if exists company_function_role_permissions_read on public.company_function_role_permissions;
create policy company_function_role_permissions_read on public.company_function_role_permissions
for select to authenticated using(public.is_active_user());

drop policy if exists company_member_function_roles_read on public.company_member_function_roles;
create policy company_member_function_roles_read on public.company_member_function_roles
for select to authenticated using(
  public.is_admin() or company_id=public.current_company_id()
);


revoke all on public.company_function_roles,public.company_permissions,
  public.company_function_role_permissions,public.company_member_function_roles,
  public.company_member_invites
from anon,authenticated;

grant select on public.company_function_roles,public.company_permissions,
  public.company_function_role_permissions,public.company_member_function_roles,
  public.company_member_invites
to authenticated;

create or replace function public.company_member_is_base_admin(p_company uuid,p_user uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select exists(
    select 1 from public.company_members cm
    where cm.company_id=p_company
      and cm.user_id=p_user
      and cm.member_role in ('company_admin','provider_admin')
  )
$$;

create or replace function public.company_user_has_permission(
  p_company uuid,p_user uuid,p_permission text
) returns boolean
language sql stable security definer
set search_path=public
as $$
  select
    public.is_admin()
    or public.company_member_is_base_admin(p_company,p_user)
    or exists(
      select 1
      from public.company_member_function_roles mr
      join public.company_function_role_permissions rp on rp.role_code=mr.role_code
      where mr.company_id=p_company
        and mr.user_id=p_user
        and rp.permission_code=p_permission
    )
$$;

create or replace function public.current_company_has_permission(p_permission text)
returns boolean
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.is_active_user() then return false; end if;
  return public.company_user_has_permission(c,auth.uid(),p_permission);
end $$;

drop policy if exists company_member_invites_read on public.company_member_invites;
create policy company_member_invites_read on public.company_member_invites
for select to authenticated using(
  public.is_admin()
  or target_user_id=auth.uid()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('company.members_manage'::text)
  )
);

create or replace function public.company_role_matrix()
returns table(
  role_code text,
  role_name text,
  role_description text,
  permission_code text,
  permission_name text,
  permission_group text
)
language plpgsql stable security definer
set search_path=public
as $$
begin
  if not public.is_active_user() then raise exception 'not authorized'; end if;
  return query
  select r.code,r.name,r.description,p.code,p.name,p.group_code
  from public.company_function_roles r
  join public.company_function_role_permissions rp on rp.role_code=r.code
  join public.company_permissions p on p.code=rp.permission_code
  order by r.sort_order,p.sort_order;
end $$;

create or replace function public.company_team_snapshot()
returns table(
  company_id uuid,
  user_id uuid,
  full_name text,
  job_title text,
  email text,
  member_role text,
  function_roles text[],
  permissions text[],
  joined_at timestamptz
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;
  if not public.company_user_has_permission(c,auth.uid(),'company.members_manage')
     and not public.company_member_is_base_admin(c,auth.uid())
  then raise exception 'not authorized'; end if;

  return query
  select
    cm.company_id,
    cm.user_id,
    p.full_name,
    p.job_title,
    u.email::text,
    cm.member_role,
    coalesce(array(
      select mr.role_code
      from public.company_member_function_roles mr
      join public.company_function_roles fr on fr.code=mr.role_code
      where mr.company_id=cm.company_id and mr.user_id=cm.user_id
      order by fr.sort_order
    ),'{}'::text[]),
    case
      when cm.member_role in ('company_admin','provider_admin')
      then coalesce(array(select cp.code from public.company_permissions cp order by cp.sort_order),'{}'::text[])
      else coalesce(array(
        select distinct rp.permission_code
        from public.company_member_function_roles mr
        join public.company_function_role_permissions rp on rp.role_code=mr.role_code
        join public.company_permissions cp on cp.code=rp.permission_code
        where mr.company_id=cm.company_id and mr.user_id=cm.user_id
        order by rp.permission_code
      ),'{}'::text[])
    end,
    cm.created_at
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id
  left join auth.users u on u.id=cm.user_id
  where cm.company_id=c
  order by
    case when cm.member_role in ('company_admin','provider_admin') then 0 else 1 end,
    coalesce(p.full_name,u.email,'');
end $$;

create or replace function public.invite_existing_user_to_company(p_email text)
returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  target uuid;
  target_role public.user_role;
  company_is_provider boolean;
  v uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission(c,auth.uid(),'company.members_manage')
  then raise exception 'not authorized'; end if;

  select u.id,p.role into target,target_role
  from auth.users u
  join public.profiles p on p.id=u.id
  where lower(u.email)=lower(trim(coalesce(p_email,'')))
    and p.is_active
  limit 1;

  if target is null then raise exception 'active WEONDU account not found'; end if;
  if target=auth.uid() then raise exception 'user is already in your company'; end if;
  if exists(select 1 from public.company_members where user_id=target)
  then raise exception 'user already belongs to a company'; end if;

  company_is_provider:=exists(select 1 from public.service_providers where company_id=c);
  if company_is_provider and target_role<>'provider' then
    raise exception 'provider company member must use a provider account';
  elsif not company_is_provider and target_role<>'customer' then
    raise exception 'business company member must use a business account';
  end if;

  insert into public.company_member_invites(
    company_id,target_user_id,email,status,invited_by,expires_at,updated_at
  ) values(
    c,target,lower(trim(p_email)),'pending',auth.uid(),clock_timestamp()+interval '7 days',clock_timestamp()
  )
  on conflict(company_id,target_user_id) where status='pending'
  do update set
    email=excluded.email,
    invited_by=auth.uid(),
    expires_at=clock_timestamp()+interval '7 days',
    updated_at=clock_timestamp()
  returning id into v;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    target,'company_invite','Şirket ekip daveti',
    'Bir WEONDU şirketi sizi ekibine davet etti. Daveti kabul veya reddetmek için işletme kurulum ekranını açın.',
    'company_invite',v
  );

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_member_invited','company_invite',v,
    jsonb_build_object('company_id',c,'user_id',target,'email',lower(trim(p_email)))
  );

  return v;
end $$;

create or replace function public.respond_company_member_invite(p_invite uuid,p_decision text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  i public.company_member_invites;
  target_role public.user_role;
  company_is_provider boolean;
begin
  select * into i from public.company_member_invites where id=p_invite for update;
  if i.id is null or i.target_user_id<>auth.uid() or i.status<>'pending'
  then raise exception 'invite not available'; end if;

  if i.expires_at<=clock_timestamp() then
    update public.company_member_invites
    set status='expired',updated_at=clock_timestamp()
    where id=i.id;
    raise exception 'invite expired';
  end if;

  if p_decision not in ('accept','reject') then raise exception 'invalid invite decision'; end if;

  if p_decision='reject' then
    update public.company_member_invites
    set status='rejected',responded_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=i.id;

    insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
    values(auth.uid(),'company_member_invite_rejected','company_invite',i.id,
      jsonb_build_object('company_id',i.company_id));
    return;
  end if;

  if exists(select 1 from public.company_members where user_id=auth.uid())
  then raise exception 'user already belongs to a company'; end if;

  select role into target_role from public.profiles where id=auth.uid() and is_active;
  company_is_provider:=exists(select 1 from public.service_providers where company_id=i.company_id);

  if company_is_provider and target_role<>'provider' then
    raise exception 'provider company member must use a provider account';
  elsif not company_is_provider and target_role<>'customer' then
    raise exception 'business company member must use a business account';
  end if;

  insert into public.company_members(company_id,user_id,member_role)
  values(i.company_id,auth.uid(),'member');

  update public.company_member_invites
  set status='accepted',responded_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=i.id;

  update public.company_member_invites
  set status='cancelled',responded_at=clock_timestamp(),updated_at=clock_timestamp()
  where target_user_id=auth.uid() and status='pending' and id<>i.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'company_invite_accepted','Ekip daveti kabul edildi',
    coalesce(p.full_name,'Bir kullanıcı')||' şirket ekibinize katıldı.',
    'company',i.company_id
  from public.company_members cm
  join public.profiles p on p.id=auth.uid()
  where cm.company_id=i.company_id
    and cm.member_role in ('company_admin','provider_admin')
    and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_member_invite_accepted','company_invite',i.id,
    jsonb_build_object('company_id',i.company_id));
end $$;

create or replace function public.my_pending_company_invites()
returns table(
  invite_id uuid,
  company_id uuid,
  company_name text,
  expires_at timestamptz,
  invited_at timestamptz
)
language sql stable security definer
set search_path=public
as $invite$
  select i.id,i.company_id,c.name,i.expires_at,i.created_at
  from public.company_member_invites i
  join public.companies c on c.id=i.company_id
  where i.target_user_id=auth.uid()
    and i.status='pending'
    and i.expires_at>clock_timestamp()
  order by i.created_at desc
$invite$;

create or replace function public.cancel_company_member_invite(p_invite uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare i public.company_member_invites; c uuid;
begin
  c:=public.current_company_id();
  select * into i from public.company_member_invites where id=p_invite for update;
  if i.id is null or i.company_id<>c or i.status<>'pending'
     or not public.current_company_has_permission('company.members_manage')
  then raise exception 'invite cannot be cancelled'; end if;

  update public.company_member_invites
  set status='cancelled',responded_at=clock_timestamp(),updated_at=clock_timestamp()
  where id=i.id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_member_invite_cancelled','company_invite',i.id,
    jsonb_build_object('company_id',c,'target_user_id',i.target_user_id));
end $$;

create or replace function public.set_company_member_function_roles(
  p_user uuid,p_roles text[]
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  roles text[];
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission(c,auth.uid(),'company.members_manage')
  then raise exception 'not authorized'; end if;
  if p_user=auth.uid() and public.company_member_is_base_admin(c,p_user)
  then raise exception 'base administrator roles are implicit and cannot be replaced'; end if;
  if not exists(select 1 from public.company_members where company_id=c and user_id=p_user)
  then raise exception 'company member not found'; end if;

  roles:=coalesce(array(
    select distinct trim(x)
    from unnest(coalesce(p_roles,'{}'::text[])) x
    where trim(x)<>''
  ),'{}'::text[]);

  if exists(
    select 1 from unnest(roles) x
    where not exists(select 1 from public.company_function_roles fr where fr.code=x)
  ) then raise exception 'invalid functional role'; end if;

  delete from public.company_member_function_roles
  where company_id=c and user_id=p_user;

  insert into public.company_member_function_roles(company_id,user_id,role_code,assigned_by)
  select c,p_user,x,auth.uid()
  from unnest(roles) x;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_member_roles_updated','company',c,
    jsonb_build_object('user_id',p_user,'roles',roles)
  );

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select p_user,'company_roles_updated','Şirket yetkileriniz güncellendi',
    case when cardinality(roles)=0
      then 'Fonksiyonel şirket rolleriniz kaldırıldı.'
      else 'Fonksiyonel şirket rolleriniz güncellendi: '||array_to_string(roles,', ')
    end,
    'company',c
  where p_user<>auth.uid();
end $$;

create or replace function public.remove_company_member(p_user uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  target_role text;
  admin_count integer;
begin
  c:=public.current_company_id();
  if c is null or not public.company_user_has_permission(c,auth.uid(),'company.members_manage')
  then raise exception 'not authorized'; end if;
  if p_user=auth.uid() then raise exception 'cannot remove yourself'; end if;

  select member_role into target_role
  from public.company_members
  where company_id=c and user_id=p_user for update;
  if target_role is null then raise exception 'company member not found'; end if;

  if target_role in ('company_admin','provider_admin') then
    select count(*)::integer into admin_count
    from public.company_members
    where company_id=c and member_role in ('company_admin','provider_admin');
    if admin_count<=1 then raise exception 'company must retain an administrator'; end if;
  end if;

  delete from public.company_members where company_id=c and user_id=p_user;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'company_member_removed','company',c,jsonb_build_object('user_id',p_user));

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  values(
    p_user,'company_member_removed','Şirket üyeliğiniz sonlandırıldı',
    'WEONDU şirket üyeliğiniz bir şirket yöneticisi tarafından sonlandırıldı.',
    'company',c
  );
end $$;

create or replace function public.set_company_member_admin(p_user uuid,p_make_admin boolean)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  my_role text;
  target_role text;
  provider_company boolean;
  admin_count integer;
begin
  c:=public.current_company_id();
  select member_role into my_role from public.company_members where company_id=c and user_id=auth.uid();
  if c is null or my_role not in ('company_admin','provider_admin') then raise exception 'not authorized'; end if;
  if p_user=auth.uid() and not p_make_admin then raise exception 'cannot demote yourself'; end if;

  select member_role into target_role from public.company_members
  where company_id=c and user_id=p_user for update;
  if target_role is null then raise exception 'company member not found'; end if;

  provider_company:=exists(select 1 from public.service_providers where company_id=c);

  if p_make_admin then
    update public.company_members
    set member_role=case when provider_company then 'provider_admin' else 'company_admin' end
    where company_id=c and user_id=p_user;
  else
    if target_role in ('company_admin','provider_admin') then
      select count(*)::integer into admin_count from public.company_members
      where company_id=c and member_role in ('company_admin','provider_admin');
      if admin_count<=1 then raise exception 'company must retain an administrator'; end if;
    end if;
    update public.company_members set member_role='member'
    where company_id=c and user_id=p_user;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'company_member_admin_changed','company',c,
    jsonb_build_object('user_id',p_user,'is_admin',p_make_admin)
  );
end $$;

-- Existing base administrators implicitly have every permission.
-- Functional roles now constrain corporate approval assignees.
create or replace function public.assert_internal_approval_member(
  p_company uuid,p_user uuid,p_permission text default null
) returns void
language plpgsql stable security definer
set search_path=public
as $$
begin
  if p_user is null or not exists(
    select 1
    from public.company_members cm
    join public.profiles p on p.id=cm.user_id
    where cm.company_id=p_company and cm.user_id=p_user and p.is_active
  ) then raise exception 'approver must be an active company member'; end if;

  if p_permission is not null
     and not public.company_user_has_permission(p_company,p_user,p_permission)
  then raise exception 'approver lacks required functional permission'; end if;
end $$;

drop function if exists public.company_internal_approval_members();

create or replace function public.company_internal_approval_members()
returns table(
  user_id uuid,
  full_name text,
  job_title text,
  member_role text,
  function_roles text[],
  permissions text[]
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.is_active_user() then raise exception 'company required'; end if;

  return query
  select
    p.id,p.full_name,p.job_title,cm.member_role,
    coalesce(array(
      select mr.role_code
      from public.company_member_function_roles mr
      join public.company_function_roles fr on fr.code=mr.role_code
      where mr.company_id=c and mr.user_id=p.id
      order by fr.sort_order
    ),'{}'::text[]),
    case when cm.member_role in ('company_admin','provider_admin')
      then coalesce(array(select cp.code from public.company_permissions cp order by cp.sort_order),'{}'::text[])
      else coalesce(array(
        select distinct rp.permission_code
        from public.company_member_function_roles mr
        join public.company_function_role_permissions rp on rp.role_code=mr.role_code
        where mr.company_id=c and mr.user_id=p.id
        order by rp.permission_code
      ),'{}'::text[])
    end
  from public.company_members cm
  join public.profiles p on p.id=cm.user_id
  where cm.company_id=c and p.is_active
  order by
    case when cm.member_role in ('company_admin','provider_admin') then 0 else 1 end,
    coalesce(p.full_name,''),
    p.id;
end $$;

-- Replace approval-chain creation with role-aware assignee validation.
create or replace function public.create_transaction_internal_approval_chain(
  p_operation uuid,
  p_gate_milestone text,
  p_title text,
  p_note text,
  p_manager uuid,
  p_budget_owner uuid,
  p_legal_compliance uuid,
  p_final_authority uuid,
  p_require_manager boolean,
  p_require_budget boolean,
  p_require_legal boolean,
  p_require_final boolean
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare
  c uuid;
  r public.transaction_rooms;
  m public.transaction_milestones;
  v uuid;
  next_user uuid;
  approved_immediately boolean:=false;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_gate_milestone for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.current_company_has_permission('approval.manage')
    or c not in (r.owner_company_id,r.counterparty_company_id)
    or m.milestone_code is null
    or p_gate_milestone='offer_accepted'
    or m.completed_at is not null
  then raise exception 'internal approval chain cannot be created'; end if;

  if (c=r.owner_company_id and m.owner_confirmed_at is not null)
    or (c=r.counterparty_company_id and m.counterparty_confirmed_at is not null)
  then raise exception 'gate milestone already externally confirmed'; end if;

  if exists(
    select 1 from public.transaction_internal_approval_chains
    where operation_id=p_operation and company_id=c and gate_milestone_code=p_gate_milestone
  ) then raise exception 'internal approval chain already exists for this gate'; end if;

  if char_length(trim(coalesce(p_title,''))) not between 2 and 180
    or char_length(coalesce(p_note,''))>3000
  then raise exception 'invalid internal approval chain'; end if;

  if coalesce(p_require_manager,false) then perform public.assert_internal_approval_member(c,p_manager,'approval.manager'); end if;
  if coalesce(p_require_budget,false) then perform public.assert_internal_approval_member(c,p_budget_owner,'approval.budget'); end if;
  if coalesce(p_require_legal,false) then perform public.assert_internal_approval_member(c,p_legal_compliance,'approval.legal'); end if;
  if coalesce(p_require_final,false) then perform public.assert_internal_approval_member(c,p_final_authority,'approval.final'); end if;

  insert into public.transaction_internal_approval_chains(
    operation_id,company_id,gate_milestone_code,title,note,status,created_by
  ) values(
    p_operation,c,p_gate_milestone,trim(p_title),nullif(trim(coalesce(p_note,'')),''),'pending',auth.uid()
  ) returning id into v;

  insert into public.transaction_internal_approval_steps(
    chain_id,step_code,title,sort_order,approver_user_id,status,decision_comment,decided_at
  ) values(
    v,'prepared_by','Hazırlayan / Talep Sahibi',10,auth.uid(),'approved','İç onay zinciri oluşturuldu.',clock_timestamp()
  );

  if coalesce(p_require_manager,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'manager','Yönetici Onayı',20,p_manager);
  end if;
  if coalesce(p_require_budget,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'budget_owner','Bütçe Sahibi Onayı',30,p_budget_owner);
  end if;
  if coalesce(p_require_legal,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'legal_compliance','Hukuk / Uyum Onayı',40,p_legal_compliance);
  end if;
  if coalesce(p_require_final,false) then
    insert into public.transaction_internal_approval_steps(chain_id,step_code,title,sort_order,approver_user_id)
    values(v,'final_authority','Nihai Şirket Onayı',50,p_final_authority);
  end if;

  insert into public.transaction_internal_approval_events(
    chain_id,operation_id,company_id,event_type,actor_id,body,metadata
  ) values(
    v,p_operation,c,'chain_created',auth.uid(),'Kurum içi onay zinciri oluşturuldu.',
    jsonb_build_object('gate_milestone',p_gate_milestone)
  );

  if not exists(
    select 1 from public.transaction_internal_approval_steps where chain_id=v and status='pending'
  ) then
    update public.transaction_internal_approval_chains
    set status='approved',completed_at=clock_timestamp(),updated_at=clock_timestamp()
    where id=v;
    approved_immediately:=true;
    insert into public.transaction_internal_approval_events(
      chain_id,operation_id,company_id,event_type,actor_id,body
    ) values(v,p_operation,c,'chain_approved',auth.uid(),'Kurum içi onay zinciri tamamlandı.');
  else
    select approver_user_id into next_user
    from public.transaction_internal_approval_steps
    where chain_id=v and status='pending'
    order by sort_order limit 1;
    if next_user is not null and next_user<>auth.uid() then
      insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
      values(next_user,'internal_approval_required','Kurum içi onayınız bekleniyor',
        trim(p_title)||' için sıranız geldi. İşlem Odası üzerinden karar verebilirsiniz.',
        'transaction_room',p_operation);
    end if;
  end if;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'internal_approval_chain_created','internal_approval_chain',v,
    jsonb_build_object('operation_id',p_operation,'company_id',c,'gate_milestone',p_gate_milestone,'approved_immediately',approved_immediately));

  return v;
end $$;



-- Transaction visibility itself is permission-scoped.
create or replace function public.can_access_transaction_room(p_operation uuid)
returns boolean
language sql stable security definer
set search_path=public
as $$
  select public.is_admin()
    or (
      public.current_company_has_permission('transaction.view')
      and exists(
        select 1 from public.transaction_rooms r
        where r.operation_id=p_operation
          and public.current_company_id() in (r.owner_company_id,r.counterparty_company_id)
      )
    )
$$;

drop policy if exists internal_approval_chains_read on public.transaction_internal_approval_chains;
create policy internal_approval_chains_read on public.transaction_internal_approval_chains
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('transaction.view')
  )
);

drop policy if exists internal_approval_steps_read on public.transaction_internal_approval_steps;
create policy internal_approval_steps_read on public.transaction_internal_approval_steps
for select to authenticated using(
  public.is_admin()
  or exists(
    select 1 from public.transaction_internal_approval_chains c
    where c.id=chain_id
      and c.company_id=public.current_company_id()
      and public.current_company_has_permission('transaction.view')
  )
);

drop policy if exists internal_approval_events_read on public.transaction_internal_approval_events;
create policy internal_approval_events_read on public.transaction_internal_approval_events
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('transaction.view')
  )
);

drop policy if exists company_compliance_checks_read on public.company_compliance_checks;
create policy company_compliance_checks_read on public.company_compliance_checks
for select to authenticated using(
  public.is_admin()
  or (
    company_id=public.current_company_id()
    and public.current_company_has_permission('compliance.view')
  )
);

create or replace function public.my_company_compliance_summary()
returns table(
  check_type text,status text,source_provider text,checked_at timestamptz,expires_at timestamptz,evidence_summary text
)
language plpgsql stable security definer
set search_path=public
as $$
declare c uuid;
begin
  c:=public.current_company_id();
  if c is null then raise exception 'company required'; end if;
  if not public.current_company_has_permission('compliance.view') then
    return;
  end if;

  return query
  select x.check_type,
    case when x.expires_at is not null and x.expires_at<=clock_timestamp() then 'expired' else x.status end,
    x.source_provider,x.checked_at,x.expires_at,x.evidence_summary
  from public.company_compliance_checks x
  where x.company_id=c
  order by x.check_type,x.checked_at desc;
end $$;

create or replace function public.restart_transaction_internal_approval_chain(
  p_chain uuid,
  p_note text
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  c public.transaction_internal_approval_chains;
  next_user uuid;
begin
  select * into c from public.transaction_internal_approval_chains where id=p_chain for update;
  if c.id is null or c.status<>'rejected'
    or c.company_id<>public.current_company_id()
    or not public.current_company_has_permission('approval.manage')
    or char_length(coalesce(p_note,''))>3000
  then raise exception 'approval chain cannot be restarted'; end if;

  update public.transaction_internal_approval_steps
  set status=case when step_code='prepared_by' then 'approved' else 'pending' end,
      approver_user_id=case when step_code='prepared_by' then auth.uid() else approver_user_id end,
      decision_comment=case when step_code='prepared_by'
        then coalesce(nullif(trim(coalesce(p_note,'')),''),'Yeniden değerlendirme başlatıldı.')
        else null end,
      decided_at=case when step_code='prepared_by' then clock_timestamp() else null end,
      updated_at=clock_timestamp()
  where chain_id=c.id;

  update public.transaction_internal_approval_chains
  set status='pending',
      revision=revision+1,
      note=case when nullif(trim(coalesce(p_note,'')),'') is null then note else trim(p_note) end,
      completed_at=null,
      updated_at=clock_timestamp()
  where id=c.id;

  insert into public.transaction_internal_approval_events(
    chain_id,operation_id,company_id,event_type,actor_id,body,metadata
  ) values(
    c.id,c.operation_id,c.company_id,'chain_restarted',auth.uid(),
    'Kurum içi onay zinciri yeniden değerlendirmeye açıldı.',
    jsonb_build_object('previous_revision',c.revision,'new_revision',c.revision+1,'note',nullif(trim(coalesce(p_note,'')),''))
  );

  select approver_user_id into next_user
  from public.transaction_internal_approval_steps
  where chain_id=c.id and status='pending'
  order by sort_order
  limit 1;

  if next_user is not null and next_user<>auth.uid() then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    values(
      next_user,'internal_approval_required','Kurum içi onay yeniden açıldı',
      c.title||' yeniden değerlendirmeye açıldı ve sıranız geldi.',
      'transaction_room',c.operation_id
    );
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=c.operation_id;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'internal_approval_chain_restarted','internal_approval_chain',c.id,
    jsonb_build_object('revision',c.revision+1,'operation_id',c.operation_id)
  );
end $$;

-- Trade permission checks are enforced through row-state triggers and acceptance RPC.
create or replace function public.enforce_market_post_create_permission()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null
     and not public.is_admin()
     and not public.current_company_has_permission('trade.create')
  then raise exception 'trade.create permission required'; end if;
  return new;
end $$;

drop trigger if exists trg_market_post_create_permission on public.market_posts;
create trigger trg_market_post_create_permission
before insert on public.market_posts
for each row execute function public.enforce_market_post_create_permission();

create or replace function public.enforce_market_response_permission()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if auth.uid() is not null
     and new.created_by=auth.uid()
     and not public.is_admin()
     and not public.current_company_has_permission('trade.respond')
  then raise exception 'trade.respond permission required'; end if;
  return new;
end $$;

drop trigger if exists trg_market_response_permission on public.market_responses;
create trigger trg_market_response_permission
before insert or update on public.market_responses
for each row execute function public.enforce_market_response_permission();

create or replace function public.accept_market_response(p_response uuid)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.market_responses;
  p public.market_posts;
  rev public.market_offer_revisions;
  phase text;
begin
  select * into r from public.market_responses where id=p_response for update;
  if r.id is null or r.status<>'submitted' then raise exception 'response not available'; end if;

  select * into p from public.market_posts where id=r.post_id for update;
  if p.id is null or p.status<>'active'
    or not public.is_company_member(p.company_id)
    or not public.current_company_has_permission('trade.accept')
  then raise exception 'not authorized'; end if;

  if exists(
    select 1 from public.market_bafo_requests b
    where b.response_id=r.id and b.status='requested'
  ) then
    raise exception 'BAFO requested; submit or cancel BAFO before acceptance';
  end if;

  if r.response_kind='offer' then
    select * into rev
    from public.market_offer_revisions
    where response_id=r.id
    order by round_no desc
    limit 1;
    phase:=case when rev.phase='bafo' then 'bafo' else 'initial' end;
  else
    phase:='interest';
  end if;

  insert into public.market_accepted_terms(
    post_id,response_id,owner_company_id,counterparty_company_id,response_kind,source_phase,
    amount,currency,lead_time_days,note,accepted_by,accepted_at
  ) values(
    p.id,r.id,p.company_id,r.company_id,r.response_kind,phase,
    case when r.response_kind='offer' then coalesce(rev.amount,r.amount) else null end,
    case when r.response_kind='offer' then coalesce(rev.currency,r.currency) else null end,
    case when r.response_kind='offer' then coalesce(rev.lead_time_days,r.lead_time_days) else r.lead_time_days end,
    case when r.response_kind='offer' then coalesce(rev.note,r.note) else r.note end,
    auth.uid(),clock_timestamp()
  )
  on conflict(post_id) do nothing;

  if not found then raise exception 'accepted terms already locked'; end if;

  update public.market_responses
  set status=case when id=r.id then 'accepted' else 'rejected' end,
      updated_at=clock_timestamp()
  where post_id=p.id and status='submitted';

  update public.market_bafo_requests
  set status='cancelled',updated_at=clock_timestamp()
  where post_id=p.id and status='requested' and response_id<>r.id;

  update public.market_posts set status='matched' where id=p.id;

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_match','Teklifiniz kabul edildi',
    'WEONDU fırsatındaki yanıtınız kabul edildi. İşlem Odası Lite açıldı.',
    'market_post',p.id
  from public.company_members cm
  where cm.company_id=r.company_id and cm.user_id<>auth.uid();

  insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
  select cm.user_id,'market_response_closed','Fırsat sonuçlandı',
    'Yanıt verdiğiniz WEONDU fırsatı başka bir eşleşmeyle sonuçlandı.',
    'market_post',p.id
  from public.market_responses other
  join public.company_members cm on cm.company_id=other.company_id
  where other.post_id=p.id and other.id<>r.id and other.status='rejected' and cm.user_id<>auth.uid();

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(
    auth.uid(),'market_response_accepted','market_post',p.id,
    jsonb_build_object(
      'response_id',r.id,
      'counterparty_company_id',r.company_id,
      'source_phase',phase,
      'amount',case when r.response_kind='offer' then coalesce(rev.amount,r.amount) else null end,
      'currency',case when r.response_kind='offer' then coalesce(rev.currency,r.currency) else null end
    )
  );
end $$;

create or replace function public.enforce_transaction_completion_permission()
returns trigger
language plpgsql security definer
set search_path=public
as $$
begin
  if new.status::text='completed'
     and old.status::text is distinct from new.status::text
     and auth.uid() is not null
     and not public.is_admin()
     and not public.current_company_has_permission('transaction.confirm')
  then raise exception 'transaction.confirm permission required for completion'; end if;
  return new;
end $$;

drop trigger if exists trg_market_completion_permission on public.market_posts;
create trigger trg_market_completion_permission
before update of status on public.market_posts
for each row execute function public.enforce_transaction_completion_permission();

drop trigger if exists trg_rental_completion_permission on public.rental_requests;
create trigger trg_rental_completion_permission
before update of status on public.rental_requests
for each row execute function public.enforce_transaction_completion_permission();

drop trigger if exists trg_transfer_completion_permission on public.transfer_listings;
create trigger trg_transfer_completion_permission
before update of status on public.transfer_listings
for each row execute function public.enforce_transaction_completion_permission();

drop trigger if exists trg_service_completion_permission on public.repair_requests;
create trigger trg_service_completion_permission
before update of status on public.repair_requests
for each row execute function public.enforce_transaction_completion_permission();

-- Functional permissions now protect transaction operations at the database boundary.

drop policy if exists transaction_room_storage_insert on storage.objects;
create policy transaction_room_storage_insert on storage.objects
for insert to authenticated with check(
  bucket_id='transaction-room-docs'
  and public.can_access_transaction_room((storage.foldername(name))[1]::uuid)
  and public.current_company_has_permission('transaction.operate')
  and (storage.foldername(name))[2] in ('shared','internal')
  and (storage.foldername(name))[3]::uuid=public.current_company_id()
);

create or replace function public.add_transaction_room_note(
  p_operation uuid,p_layer text,p_entry_type text,p_body text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare c uuid; v uuid;
begin
  c:=public.current_company_id();
  if c is null
    or not public.can_access_transaction_room(p_operation)
    or not public.current_company_has_permission('transaction.operate')
  then raise exception 'not authorized'; end if;
  if p_layer not in ('shared','internal')
     or p_entry_type not in ('note','decision','milestone')
     or p_body is null or char_length(trim(p_body)) not between 1 and 6000
  then raise exception 'invalid room note'; end if;

  insert into public.transaction_room_notes(operation_id,company_id,created_by,layer,entry_type,body)
  values(p_operation,c,auth.uid(),p_layer,p_entry_type,trim(p_body))
  returning id into v;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_room_note_added','transaction_room',p_operation,
    jsonb_build_object('note_id',v,'layer',p_layer,'entry_type',p_entry_type));
  return v;
end $$;

create or replace function public.register_transaction_room_document(
  p_operation uuid,p_layer text,p_title text,p_storage_path text,p_mime_type text,p_file_size bigint
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare c uuid; expected_prefix text; v uuid;
begin
  c:=public.current_company_id();
  if c is null
    or not public.can_access_transaction_room(p_operation)
    or not public.current_company_has_permission('transaction.operate')
  then raise exception 'not authorized'; end if;
  if p_layer not in ('shared','internal')
     or p_title is null or char_length(trim(p_title)) not between 1 and 180
     or p_file_size not between 1 and 20971520
     or char_length(coalesce(p_mime_type,'')) not between 3 and 120
  then raise exception 'invalid room document'; end if;

  expected_prefix:=p_operation::text||'/'||p_layer||'/'||c::text||'/';
  if p_storage_path is null or left(p_storage_path,char_length(expected_prefix))<>expected_prefix
  then raise exception 'invalid storage path'; end if;

  if not exists(
    select 1 from storage.objects o
    where o.bucket_id='transaction-room-docs'
      and o.name=p_storage_path
      and o.owner_id=auth.uid()::text
  ) then raise exception 'uploaded storage object required'; end if;

  insert into public.transaction_room_documents(
    operation_id,company_id,uploaded_by,layer,title,storage_path,mime_type,file_size
  ) values(
    p_operation,c,auth.uid(),p_layer,trim(p_title),p_storage_path,p_mime_type,p_file_size
  ) returning id into v;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
  return v;
end $$;

create or replace function public.register_transaction_room_document_v2(
  p_operation uuid,p_layer text,p_title text,p_storage_path text,p_mime_type text,p_file_size bigint,p_milestone text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare c uuid; expected_prefix text; v uuid;
begin
  c:=public.current_company_id();
  if c is null
    or not public.can_access_transaction_room(p_operation)
    or not public.current_company_has_permission('transaction.operate')
  then raise exception 'not authorized'; end if;
  if p_layer not in ('shared','internal')
     or p_title is null or char_length(trim(p_title)) not between 1 and 180
     or p_file_size not between 1 and 20971520
     or char_length(coalesce(p_mime_type,'')) not between 3 and 120
  then raise exception 'invalid room document'; end if;

  if p_milestone is not null then
    if p_layer<>'shared' then raise exception 'milestone evidence must be shared'; end if;
    if not exists(
      select 1 from public.transaction_milestones
      where operation_id=p_operation and milestone_code=p_milestone
    ) then raise exception 'milestone not found'; end if;
  end if;

  expected_prefix:=p_operation::text||'/'||p_layer||'/'||c::text||'/';
  if p_storage_path is null or left(p_storage_path,char_length(expected_prefix))<>expected_prefix
  then raise exception 'invalid storage path'; end if;

  if not exists(
    select 1 from storage.objects o
    where o.bucket_id='transaction-room-docs'
      and o.name=p_storage_path
      and o.owner_id=auth.uid()::text
  ) then raise exception 'uploaded storage object required'; end if;

  insert into public.transaction_room_documents(
    operation_id,company_id,uploaded_by,layer,title,storage_path,mime_type,file_size,milestone_code
  ) values(
    p_operation,c,auth.uid(),p_layer,trim(p_title),p_storage_path,p_mime_type,p_file_size,p_milestone
  )
  returning id into v;

  if p_milestone is not null then
    insert into public.transaction_milestone_events(
      operation_id,milestone_code,event_type,actor_id,company_id,body,metadata
    ) values(
      p_operation,p_milestone,'document_linked',auth.uid(),c,'Aşamaya ortak belge bağlandı',
      jsonb_build_object('document_id',v,'title',trim(p_title))
    );
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
  return v;
end $$;

create or replace function public.configure_transaction_milestone(
  p_operation uuid,p_code text,p_due_at timestamptz,p_acceptance_criteria text,
  p_document_required boolean,p_is_required boolean
) returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  m public.transaction_milestones;
  c uuid;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_code for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.can_access_transaction_room(p_operation)
    or not public.current_company_has_permission('transaction.operate')
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

  if m.completed_at is not null or m.owner_confirmed_at is not null or m.counterparty_confirmed_at is not null
    or exists(
      select 1 from public.transaction_milestones x
      where x.operation_id=p_operation and x.sort_order>m.sort_order
        and (x.owner_confirmed_at is not null or x.counterparty_confirmed_at is not null or x.completed_at is not null)
    )
  then raise exception 'milestone configuration is locked after confirmation activity'; end if;

  if char_length(coalesce(p_acceptance_criteria,''))>3000
    or (not m.optional_allowed and coalesce(p_is_required,true)<>m.is_required)
  then raise exception 'invalid milestone configuration'; end if;

  update public.transaction_milestones
  set due_at=p_due_at,
      acceptance_criteria=nullif(trim(coalesce(p_acceptance_criteria,'')),''),
      document_required=coalesce(p_document_required,false),
      is_required=case when optional_allowed then coalesce(p_is_required,false) else true end,
      updated_at=clock_timestamp()
  where operation_id=p_operation and milestone_code=p_code;

  insert into public.transaction_milestone_events(
    operation_id,milestone_code,event_type,actor_id,company_id,body,metadata
  ) values(
    p_operation,p_code,'configured',auth.uid(),c,'Aşama koşulları güncellendi',
    jsonb_build_object(
      'due_at',p_due_at,
      'document_required',coalesce(p_document_required,false),
      'is_required',case when m.optional_allowed then coalesce(p_is_required,false) else true end
    )
  );

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

create or replace function public.revoke_transaction_milestone(p_operation uuid,p_code text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  m public.transaction_milestones;
  c uuid;
  reset_count integer;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_code for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.can_access_transaction_room(p_operation)
    or not public.current_company_has_permission('transaction.confirm')
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

  if c=r.owner_company_id then
    if m.owner_confirmed_at is null then raise exception 'no confirmation to revoke'; end if;
    update public.transaction_milestones
    set owner_confirmed_at=null,owner_confirmed_by=null,completed_at=null,updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
  elsif c=r.counterparty_company_id then
    if m.counterparty_confirmed_at is null then raise exception 'no confirmation to revoke'; end if;
    update public.transaction_milestones
    set counterparty_confirmed_at=null,counterparty_confirmed_by=null,completed_at=null,updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
  else
    raise exception 'not authorized';
  end if;

  insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
  values(p_operation,p_code,'revoked',auth.uid(),c,'Aşama onayı geri alındı');

  update public.transaction_milestones
  set owner_confirmed_at=null,owner_confirmed_by=null,
      counterparty_confirmed_at=null,counterparty_confirmed_by=null,
      completed_at=null,updated_at=clock_timestamp()
  where operation_id=p_operation and sort_order>m.sort_order
    and (owner_confirmed_at is not null or counterparty_confirmed_at is not null or completed_at is not null);

  get diagnostics reset_count=row_count;
  if reset_count>0 then
    insert into public.transaction_milestone_events(
      operation_id,milestone_code,event_type,actor_id,company_id,body,metadata
    ) values(
      p_operation,p_code,'downstream_reset',auth.uid(),c,
      'Önceki aşama geri alındığı için sonraki onaylar sıfırlandı',
      jsonb_build_object('reset_milestones',reset_count)
    );
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

create or replace function public.open_transaction_case(
  p_operation uuid,p_case_type text,p_requested_resolution text,p_description text
) returns uuid
language plpgsql security definer
set search_path=public
as $$
declare c uuid; r public.transaction_rooms; v uuid;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('transaction.dispute')
  then raise exception 'not authorized'; end if;
  select * into r from public.transaction_rooms where operation_id=p_operation;
  if r.operation_id is null or c not in (r.owner_company_id,r.counterparty_company_id)
  then raise exception 'not authorized'; end if;
  if r.status='cancelled' then raise exception 'cancelled transaction'; end if;
  if p_case_type not in ('quality','delivery','quantity','payment','technical','warranty','other')
    or char_length(trim(coalesce(p_requested_resolution,''))) not between 2 and 1000
    or char_length(trim(coalesce(p_description,''))) not between 10 and 8000
  then raise exception 'invalid case'; end if;

  insert into public.transaction_cases(
    operation_id,opened_by,opened_company_id,case_type,requested_resolution,description,status
  ) values(
    p_operation,auth.uid(),c,p_case_type,trim(p_requested_resolution),trim(p_description),'open'
  ) returning id into v;

  insert into public.transaction_case_events(case_id,actor_id,actor_company_id,event_type,body)
  values(v,auth.uid(),c,'opened',trim(p_description));

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_case_opened','transaction_case',v,
    jsonb_build_object('operation_id',p_operation,'case_type',p_case_type));
  return v;
end $$;

create or replace function public.respond_transaction_case(p_case uuid,p_body text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare c uuid; tc public.transaction_cases; r public.transaction_rooms;
begin
  c:=public.current_company_id();
  if c is null or not public.current_company_has_permission('transaction.dispute')
  then raise exception 'not authorized'; end if;
  select * into tc from public.transaction_cases where id=p_case;
  if tc.id is null then raise exception 'case not found'; end if;
  select * into r from public.transaction_rooms where operation_id=tc.operation_id;
  if c not in (r.owner_company_id,r.counterparty_company_id) then raise exception 'not authorized'; end if;
  if tc.status in ('resolved','closed') then raise exception 'case closed'; end if;
  if char_length(trim(coalesce(p_body,''))) not between 1 and 8000 then raise exception 'invalid response'; end if;

  insert into public.transaction_case_events(case_id,actor_id,actor_company_id,event_type,body)
  values(p_case,auth.uid(),c,'response',trim(p_body));
  update public.transaction_cases set
    status=case when c=opened_company_id then 'waiting_counterparty' else 'under_review' end,
    updated_at=clock_timestamp()
  where id=p_case;

  insert into public.audit_logs(actor_id,action,entity_type,entity_id,metadata)
  values(auth.uid(),'transaction_case_response','transaction_case',p_case,
    jsonb_build_object('operation_id',tc.operation_id));
end $$;

-- Member permissions also protect critical transaction actions.
create or replace function public.confirm_transaction_milestone(p_operation uuid,p_code text)
returns void
language plpgsql security definer
set search_path=public
as $$
declare
  r public.transaction_rooms;
  m public.transaction_milestones;
  c uuid;
  prior_incomplete integer;
  first_confirmation boolean;
  completed_now boolean:=false;
begin
  c:=public.current_company_id();
  select * into r from public.transaction_rooms where operation_id=p_operation for update;
  select * into m from public.transaction_milestones
    where operation_id=p_operation and milestone_code=p_code for update;

  if c is null or r.operation_id is null or r.status<>'open'
    or not public.can_access_transaction_room(p_operation)
    or not public.current_company_has_permission('transaction.confirm')
    or m.milestone_code is null or p_code='offer_accepted'
  then raise exception 'not authorized'; end if;

  if not public.transaction_trust_gate_ready(p_operation)
  then raise exception 'transaction trust gate must be clear before milestone confirmation'; end if;

  if not public.internal_approval_gate_ready(p_operation,c,p_code)
  then raise exception 'internal company approval required before external milestone confirmation'; end if;

  select count(*)::integer into prior_incomplete
  from public.transaction_milestones x
  where x.operation_id=p_operation and x.sort_order<m.sort_order and x.is_required and x.completed_at is null;
  if prior_incomplete<>0 then raise exception 'previous required milestone must be completed first'; end if;

  if m.document_required and not exists(
    select 1 from public.transaction_room_documents d
    where d.operation_id=p_operation and d.milestone_code=p_code and d.layer='shared'
  ) then raise exception 'shared milestone document required'; end if;

  first_confirmation:=m.owner_confirmed_at is null and m.counterparty_confirmed_at is null;
  if first_confirmation and m.responsible_company_id is not null and c<>m.responsible_company_id
  then raise exception 'responsible party must confirm first'; end if;

  if c=r.owner_company_id then
    if m.owner_confirmed_at is not null then raise exception 'already confirmed'; end if;
    update public.transaction_milestones
    set owner_confirmed_at=clock_timestamp(),owner_confirmed_by=auth.uid(),updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
    insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
    values(p_operation,p_code,'owner_confirmed',auth.uid(),c,'İşlem sahibi aşamayı onayladı');
  elsif c=r.counterparty_company_id then
    if m.counterparty_confirmed_at is not null then raise exception 'already confirmed'; end if;
    update public.transaction_milestones
    set counterparty_confirmed_at=clock_timestamp(),counterparty_confirmed_by=auth.uid(),updated_at=clock_timestamp()
    where operation_id=p_operation and milestone_code=p_code;
    insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
    values(p_operation,p_code,'counterparty_confirmed',auth.uid(),c,'Karşı taraf aşamayı onayladı');
  else
    raise exception 'not authorized';
  end if;

  update public.transaction_milestones
  set completed_at=clock_timestamp(),updated_at=clock_timestamp()
  where operation_id=p_operation and milestone_code=p_code
    and owner_confirmed_at is not null and counterparty_confirmed_at is not null
    and completed_at is null;

  if found then
    completed_now:=true;
    insert into public.transaction_milestone_events(operation_id,milestone_code,event_type,actor_id,company_id,body)
    values(p_operation,p_code,'completed',auth.uid(),c,'Aşama iki taraflı onayla tamamlandı');
  end if;

  if completed_now then
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'milestone_completed','İşlem aşaması tamamlandı',
      m.title||' aşaması iki taraflı onayla tamamlandı.','transaction_room',p_operation
    from public.company_members cm
    where cm.company_id in (r.owner_company_id,r.counterparty_company_id) and cm.user_id<>auth.uid();
  else
    insert into public.notifications(user_id,type,title,body,entity_type,entity_id)
    select cm.user_id,'milestone_confirmation_needed','Aşama onayınız bekleniyor',
      m.title||' aşamasında karşı tarafın onayı kaydedildi. İnceleyip onaylayabilirsiniz.',
      'transaction_room',p_operation
    from public.company_members cm
    where cm.company_id in (r.owner_company_id,r.counterparty_company_id) and cm.company_id<>c;
  end if;

  update public.transaction_rooms set updated_at=clock_timestamp() where operation_id=p_operation;
end $$;

revoke execute on function public.company_member_is_base_admin(uuid,uuid),
  public.company_user_has_permission(uuid,uuid,text),
  public.current_company_has_permission(text),
  public.company_role_matrix(),
  public.company_team_snapshot(),
  public.invite_existing_user_to_company(text),
  public.respond_company_member_invite(uuid,text),
  public.my_pending_company_invites(),
  public.cancel_company_member_invite(uuid),
  public.set_company_member_function_roles(uuid,text[]),
  public.remove_company_member(uuid),
  public.set_company_member_admin(uuid,boolean)
from public,anon;

grant execute on function public.current_company_has_permission(text),
  public.company_role_matrix(),
  public.company_team_snapshot(),
  public.invite_existing_user_to_company(text),
  public.respond_company_member_invite(uuid,text),
  public.my_pending_company_invites(),
  public.cancel_company_member_invite(uuid),
  public.set_company_member_function_roles(uuid,text[]),
  public.remove_company_member(uuid),
  public.set_company_member_admin(uuid,boolean)
to authenticated;

revoke execute on function public.company_member_is_base_admin(uuid,uuid),
  public.company_user_has_permission(uuid,uuid,text)
from authenticated;

-- Replace old 2-arg helper exposure with the role-aware 3-arg variant.
revoke execute on function public.assert_internal_approval_member(uuid,uuid) from public,anon,authenticated;
revoke execute on function public.assert_internal_approval_member(uuid,uuid,text) from public,anon,authenticated;

commit;
