
create table if not exists public.transaction_rooms(
  operation_id uuid primary key references public.core_operations(id) on delete cascade,
  module_code text not null references public.weondu_modules(code),
  owner_company_id uuid not null references public.companies(id),
  counterparty_company_id uuid not null references public.companies(id),
  status text not null default 'open',
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint transaction_room_distinct_parties check(owner_company_id<>counterparty_company_id),
  constraint transaction_room_status check(status in ('open','completed','cancelled'))
);

create table if not exists public.transaction_room_notes(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  company_id uuid not null references public.companies(id),
  created_by uuid not null references public.profiles(id),
  layer text not null,
  entry_type text not null,
  body text not null,
  created_at timestamptz not null default now(),
  constraint transaction_room_note_layer check(layer in ('shared','internal')),
  constraint transaction_room_note_type check(entry_type in ('note','decision','milestone')),
  constraint transaction_room_note_body check(char_length(body) between 1 and 6000)
);

create table if not exists public.transaction_room_documents(
  id uuid primary key default gen_random_uuid(),
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  company_id uuid not null references public.companies(id),
  uploaded_by uuid not null references public.profiles(id),
  layer text not null,
  title text not null,
  storage_path text not null unique,
  mime_type text not null,
  file_size bigint not null,
  created_at timestamptz not null default now(),
  constraint transaction_room_doc_layer check(layer in ('shared','internal')),
  constraint transaction_room_doc_title check(char_length(title) between 1 and 180),
  constraint transaction_room_doc_size check(file_size between 1 and 20971520)
);

create table if not exists public.transaction_room_steps(
  operation_id uuid not null references public.transaction_rooms(operation_id) on delete cascade,
  step_code text not null,
  title text not null,
  sort_order integer not null,
  owner_confirmed_at timestamptz,
  owner_confirmed_by uuid references public.profiles(id),
  counterparty_confirmed_at timestamptz,
  counterparty_confirmed_by uuid references public.profiles(id),
  updated_at timestamptz not null default now(),
  primary key(operation_id,step_code),
  constraint transaction_room_step_code check(step_code in ('offer_accepted','documents_ready','delivery_or_work','completion_ready')),
  constraint transaction_room_step_title check(char_length(title) between 2 and 160)
);

create index if not exists transaction_rooms_owner_idx on public.transaction_rooms(owner_company_id,status,updated_at desc);
create index if not exists transaction_rooms_counterparty_idx on public.transaction_rooms(counterparty_company_id,status,updated_at desc);
create index if not exists transaction_room_notes_operation_idx on public.transaction_room_notes(operation_id,created_at desc);
create index if not exists transaction_room_documents_operation_idx on public.transaction_room_documents(operation_id,created_at desc);

alter table public.transaction_rooms enable row level security;
alter table public.transaction_room_notes enable row level security;
alter table public.transaction_room_documents enable row level security;
alter table public.transaction_room_steps enable row level security;
