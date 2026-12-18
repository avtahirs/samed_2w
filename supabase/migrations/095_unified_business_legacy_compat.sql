begin;

create or replace function public.create_company_profile_for_current_user(
  p_name text,p_city text,p_sector text,p_website text,p_tax text,p_address text,p_job_title text,p_phone text
) returns uuid
language plpgsql
security definer
set search_path=public
as $$
declare v_company uuid; v_role public.user_role;
begin
 select role into v_role from public.profiles where id=auth.uid() and is_active for update;
 if v_role is null or v_role='admin' then raise exception 'not authorized'; end if;
 if exists(select 1 from public.company_members where user_id=auth.uid()) then raise exception 'membership already exists'; end if;

 if p_name is null or length(trim(p_name)) not between 2 and 200
    or p_city is null or length(trim(p_city)) not between 2 and 100
    or length(coalesce(p_sector,''))>160
    or length(coalesce(p_website,''))>300
    or length(coalesce(p_tax,''))>30
    or length(coalesce(p_address,''))>500
    or length(coalesce(p_job_title,''))>120
    or length(coalesce(p_phone,''))>40
 then raise exception 'invalid company data'; end if;

 insert into public.companies(name,city,sector,website,tax_number,address)
 values(
   trim(p_name),trim(p_city),nullif(trim(p_sector),''),
   nullif(trim(p_website),''),nullif(trim(p_tax),''),nullif(trim(p_address),'')
 ) returning id into v_company;

 insert into public.company_members(company_id,user_id,member_role)
 values(
   v_company,
   auth.uid(),
   case when v_role='provider' then 'provider_admin' else 'company_admin' end
 );

 if v_role='provider' then
   insert into public.service_providers(company_id,public_name)
   values(v_company,trim(p_name));
 end if;

 update public.profiles
 set role=case when role='professional' then 'customer'::public.user_role else role end,
     job_title=nullif(trim(p_job_title),''),
     phone=nullif(trim(p_phone),'')
 where id=auth.uid();

 return v_company;
end $$;

commit;