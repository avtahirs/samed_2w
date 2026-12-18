-- WEONDU Core v1.4 — module registry and shared provider capabilities
-- Non-breaking migration: existing WEONDU Servis repair workflow remains intact.

create table if not exists public.weondu_modules (
  code text primary key,
  name text not null,
  status text not null default 'planned' check (status in ('active','beta','planned','disabled')),
  sort_order int not null default 100,
  created_at timestamptz not null default now()
);

insert into public.weondu_modules(code,name,status,sort_order) values
  ('service','WEONDU Servis','active',10),
  ('rental','WEONDU Kirala','planned',20),
  ('mission','WEONDU Görev','planned',30),
  ('sample','WEONDU Numune','planned',40),
  ('liquidation','WEONDU Tasfiye','planned',50)
on conflict (code) do update set name=excluded.name, status=excluded.status, sort_order=excluded.sort_order;

create table if not exists public.provider_module_capabilities (
  id uuid primary key default gen_random_uuid(),
  provider_id uuid not null references public.service_providers(id) on delete cascade,
  module_code text not null references public.weondu_modules(code) on delete cascade,
  capability text not null,
  verified boolean not null default false,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique(provider_id,module_code,capability)
);

alter table public.provider_module_capabilities enable row level security;

create policy provider_module_caps_read on public.provider_module_capabilities
for select to authenticated using (
  public.is_admin()
  or provider_id=public.provider_id_for_user()
  or verified=true
);

create policy provider_module_caps_admin_write on public.provider_module_capabilities
for all to authenticated using (public.is_admin()) with check (public.is_admin());

alter table public.repair_requests add column if not exists module_code text not null default 'service'
  references public.weondu_modules(code);

create index if not exists repair_requests_module_code_idx on public.repair_requests(module_code);

comment on table public.weondu_modules is 'WEONDU product-module registry. One brand/domain/account, multiple vertical modules.';
comment on table public.provider_module_capabilities is 'Verified capabilities a provider can offer across WEONDU modules.';
