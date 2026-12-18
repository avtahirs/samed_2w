-- Shared operation identity, without implementing any planned module.
begin;
alter table public.weondu_modules enable row level security;
create policy modules_read on public.weondu_modules for select to anon,authenticated using(true);
create policy module_caps_read on public.provider_module_capabilities for select to authenticated
 using(public.is_active_user() and (public.is_admin() or provider_id=public.provider_id_for_user() or verified));
grant select on public.weondu_modules to anon,authenticated;
-- Capability verification is server/admin controlled. Metadata is never public API data.
grant select(id,provider_id,module_code,capability,verified,created_at) on public.provider_module_capabilities to authenticated;

create table public.core_operations (
 id uuid primary key default gen_random_uuid(),
 module_code text not null references public.weondu_modules(code),
 company_id uuid not null references public.companies(id),
 created_by uuid not null references public.profiles(id),
 status text not null check(char_length(status) between 1 and 80),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(id,company_id,module_code)
);
alter table public.core_operations enable row level security;
create index core_operations_company_module_idx on public.core_operations(company_id,module_code,created_at desc);
insert into public.core_operations(id,module_code,company_id,created_by,status,created_at)
 select id,'service',company_id,created_by,status::text,created_at from public.repair_requests;
-- A repair request always belongs to Servis. Rental must have its own domain table.
alter table public.repair_requests add constraint repair_module_service check(module_code='service');
alter table public.repair_requests add column operation_id uuid;
update public.repair_requests set operation_id=id;
alter table public.repair_requests alter column operation_id set not null;
alter table public.repair_requests add constraint repair_operation_identity check(operation_id=id);
alter table public.repair_requests add constraint repair_operation_fk foreign key(operation_id,company_id,module_code)
 references public.core_operations(id,company_id,module_code);
alter table public.repair_requests add constraint repair_operation_unique unique(operation_id);
alter table public.transactions add column operation_id uuid references public.core_operations(id);
update public.transactions t set operation_id=r.operation_id from public.repair_requests r where r.id=t.request_id;
alter table public.transactions alter column operation_id set not null;
alter table public.transactions add constraint transaction_operation_unique unique(operation_id);
-- Existing request_id relationship remains intact; future modules extend finance through operation_id.
create function public.sync_service_operation() returns trigger
 language plpgsql security definer set search_path=public as $$
begin
 if tg_op='INSERT' then
  if new.module_code<>'service' then raise exception 'repair module must be service'; end if;
  new.operation_id:=new.id;
  insert into public.core_operations(id,module_code,company_id,created_by,status,created_at)
   values(new.id,'service',new.company_id,new.created_by,new.status::text,new.created_at);
 else
  if new.company_id<>old.company_id or new.module_code<>old.module_code or new.created_by<>old.created_by
   or new.operation_id<>old.operation_id then raise exception 'operation identity is immutable'; end if;
  update public.core_operations set status=new.status::text,updated_at=clock_timestamp() where id=new.operation_id;
 end if;
 return new;
end $$;
create trigger sync_service_operation before insert or update on public.repair_requests
 for each row execute function public.sync_service_operation();
create function public.sync_transaction_operation() returns trigger
 language plpgsql security definer set search_path=public as $$
begin
 select operation_id into new.operation_id from public.repair_requests where id=new.request_id;
 if new.operation_id is null then raise exception 'service transaction requires an operation'; end if;
 return new;
end $$;
create trigger sync_transaction_operation before insert or update on public.transactions
 for each row execute function public.sync_transaction_operation();
create policy operations_read on public.core_operations for select to authenticated using(
 public.is_active_user() and (public.is_admin() or public.is_company_member(company_id)
 or (module_code='service' and public.can_view_request(id))));
grant select on public.core_operations to authenticated;
revoke all on public.core_operations from anon;
revoke execute on function public.sync_service_operation(),public.sync_transaction_operation() from public,anon,authenticated;
comment on table public.core_operations is 'WEONDU shared identity/ownership envelope. Domain workflows remain module-specific; no client mutation.';
comment on column public.transactions.operation_id is 'Shared finance identity. request_id remains mandatory for this Servis-only pilot.';
commit;
