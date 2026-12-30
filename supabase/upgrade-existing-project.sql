-- On-Phone Express existing-project upgrade bundle.
-- Use when supabase/schema.sql has already been applied.
-- Run this bundle ONCE in the Supabase SQL Editor. It installs the security patch,
-- individual/business customer features, content tables, and Storage bucket/policies.
-- Do not rerun schema.sql or this bundle after it succeeds.


-- ============================================================================
-- SECURITY PATCH (security_patch.sql)
-- ============================================================================

-- Apply this small patch after the original schema if it has already been installed.
-- Checks staff identity before looking up a delivery ID, so anonymous calls reveal no IDs.
create or replace function public.update_delivery_status(p_delivery_id uuid,p_status public.delivery_status)
returns void language plpgsql security definer set search_path=public as $$
declare current_status public.delivery_status; assigned_rider uuid;
begin
 if not public.has_staff_role(array['owner','admin','dispatch','rider']::public.staff_role[]) then raise exception 'Staff access required.'; end if;
 select status,rider_id into current_status,assigned_rider from public.deliveries where id=p_delivery_id for update;
 if not found then raise exception 'Delivery not found.'; end if;
 if public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]) then
  update public.deliveries set status=p_status where id=p_delivery_id;
 elsif assigned_rider in (select id from public.riders where profile_id=auth.uid()) then
  if p_status not in ('collected','in_transit','delivered','failed') then raise exception 'Riders can only report collection and delivery progress.'; end if;
  if current_status not in ('assigned','collected','in_transit') then raise exception 'This delivery is not ready for a rider update.'; end if;
  update public.deliveries set status=p_status where id=p_delivery_id;
 else raise exception 'You cannot update this delivery.';
 end if;
end $$;
revoke all on function public.update_delivery_status(uuid,public.delivery_status) from public;
grant execute on function public.update_delivery_status(uuid,public.delivery_status) to authenticated;


-- ============================================================================
-- CUSTOMER, DRIVER CHAT AND BUSINESS PORTAL (customer-business-portal.sql)
-- ============================================================================

-- On-Phone customer messaging, arrival alerts, and optional business accounts.
-- Apply after schema.sql and security_patch.sql in the Supabase SQL Editor.

create type public.business_approval_status as enum ('pending','active','paused','rejected');
create type public.business_member_role as enum ('owner','booker','viewer');
create type public.recurring_frequency as enum ('weekly','monthly');

create table public.business_accounts (
  id uuid primary key default gen_random_uuid(),
  company_name text not null,
  contact_name text not null,
  contact_phone text not null,
  owner_user_id uuid not null unique references auth.users(id) on delete cascade,
  approval_status public.business_approval_status not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.business_members (
  business_id uuid not null references public.business_accounts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role public.business_member_role not null default 'owner',
  active boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (business_id,user_id)
);

alter table public.deliveries add column business_id uuid references public.business_accounts(id) on delete set null;
alter table public.deliveries add column recurring_plan_id uuid;
alter table public.deliveries add constraint deliveries_recurring_run_unique unique (recurring_plan_id,scheduled_at);

create table public.business_recurring_plans (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.business_accounts(id) on delete cascade,
  created_by uuid not null references auth.users(id) on delete restrict,
  plan_name text not null,
  recipient_name text not null,
  recipient_phone text not null,
  pickup text not null,
  dropoff text not null,
  service text not null default 'Bike Rapid',
  package_type text not null default 'Small parcel',
  package_details text,
  frequency public.recurring_frequency not null,
  next_run_at timestamptz not null,
  agreed_rate numeric(12,2),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.deliveries add constraint deliveries_recurring_plan_fk foreign key (recurring_plan_id) references public.business_recurring_plans(id) on delete set null;

create table public.delivery_messages (
  id uuid primary key default gen_random_uuid(),
  delivery_id uuid not null references public.deliveries(id) on delete cascade,
  sender_kind text not null check (sender_kind in ('customer','rider','staff','business')),
  sender_user_id uuid references auth.users(id) on delete set null,
  sender_label text not null,
  body text not null check (length(trim(body)) between 1 and 2000),
  callback_phone text,
  created_at timestamptz not null default now()
);
create index delivery_messages_delivery_created_idx on public.delivery_messages(delivery_id,created_at);

create table public.delivery_arrival_notices (
  id uuid primary key default gen_random_uuid(),
  delivery_id uuid not null unique references public.deliveries(id) on delete cascade,
  created_at timestamptz not null default now(),
  acknowledged_at timestamptz
);

create or replace function public.has_business_access(p_business_id uuid,allowed public.business_member_role[] default array['owner','booker','viewer']::public.business_member_role[])
returns boolean language sql stable security definer set search_path=public,auth as $$
  select exists(
    select 1 from public.business_members m
    join public.business_accounts b on b.id=m.business_id
    where m.business_id=p_business_id and m.user_id=auth.uid() and m.active
      and m.role=any(allowed) and b.approval_status='active'
  );
$$;

create or replace function public.business_can_view_assigned_rider(p_rider_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1
    from public.deliveries d
    where d.rider_id = p_rider_id
      and d.business_id is not null
      and public.has_business_access(d.business_id)
  );
$$;
revoke all on function public.business_can_view_assigned_rider(uuid) from public, anon;
grant execute on function public.business_can_view_assigned_rider(uuid) to authenticated;

-- Business users sign up through business.html. Only signups carrying the business marker
-- create a pending account; owners approve it from the staff dashboard.
create or replace function public.handle_business_auth_signup()
returns trigger language plpgsql security definer set search_path=public,auth as $$
declare business_id uuid;
begin
  if new.raw_user_meta_data->>'account_type' = 'onphone_business' then
    insert into public.business_accounts(company_name,contact_name,contact_phone,owner_user_id)
    values (
      left(coalesce(new.raw_user_meta_data->>'company_name',''),160),
      left(coalesce(new.raw_user_meta_data->>'contact_name',''),120),
      left(coalesce(new.raw_user_meta_data->>'contact_phone',''),40),
      new.id
    ) returning id into business_id;
    insert into public.business_members(business_id,user_id,role) values(business_id,new.id,'owner');
  end if;
  return new;
end $$;
drop trigger if exists on_business_auth_signup on auth.users;
create trigger on_business_auth_signup after insert on auth.users
for each row execute function public.handle_business_auth_signup();

-- Callback phone is stored as a separate first message so assigned staff/riders can see it.
create or replace function public.request_delivery_with_callback(
 p_customer_name text,p_customer_phone text,p_customer_email text,p_recipient_name text,p_recipient_phone text,
 p_pickup text,p_dropoff text,p_service text,p_package_type text,p_package_details text,p_scheduled_at timestamptz,
 p_rider_callback_phone text
) returns table(reference text,tracking_token uuid)
language plpgsql security definer set search_path=public as $$
declare new_id uuid; new_ref text; new_token uuid;
begin
 if length(trim(p_customer_name)) not between 2 and 120 or length(trim(p_customer_phone)) not between 5 and 40
  or length(trim(p_recipient_name)) not between 2 and 120 or length(trim(p_recipient_phone)) not between 5 and 40
  or length(trim(p_pickup)) not between 2 and 240 or length(trim(p_dropoff)) not between 2 and 240 then
  raise exception 'Please check the required booking details.';
 end if;
 insert into public.deliveries as d(customer_name,customer_phone,customer_email,recipient_name,recipient_phone,pickup,dropoff,service,package_type,package_details,scheduled_at,source)
 values(trim(p_customer_name),trim(p_customer_phone),nullif(trim(coalesce(p_customer_email,'')),''),trim(p_recipient_name),trim(p_recipient_phone),trim(p_pickup),trim(p_dropoff),left(coalesce(p_service,'Bike Rapid'),100),left(coalesce(p_package_type,'Other'),100),left(coalesce(p_package_details,''),2000),p_scheduled_at,'website')
 returning d.id,d.reference,d.tracking_token into new_id,new_ref,new_token;
 if nullif(trim(coalesce(p_rider_callback_phone,'')),'') is not null then
  insert into public.delivery_messages(delivery_id,sender_kind,sender_label,body,callback_phone)
  values(new_id,'customer',left(trim(p_customer_name),120),'Please call this additional number if needed.',left(trim(p_rider_callback_phone),40));
 end if;
 return query select new_ref,new_token;
end $$;
revoke all on function public.request_delivery_with_callback(text,text,text,text,text,text,text,text,text,text,timestamptz,text) from public;
grant execute on function public.request_delivery_with_callback(text,text,text,text,text,text,text,text,text,text,timestamptz,text) to anon,authenticated;

create or replace function public.customer_delivery_portal(p_reference text,p_token uuid)
returns jsonb language plpgsql stable security definer set search_path=public as $$
declare result jsonb;
begin
  select jsonb_build_object(
    'reference',d.reference,'status',d.status,'pickup',d.pickup,'dropoff',d.dropoff,
    'service',d.service,'package_type',d.package_type,'scheduled_at',d.scheduled_at,
    'created_at',d.created_at,'updated_at',d.updated_at,
    'rider',case when r.id is null then null else jsonb_build_object('name',r.name,'phone',r.phone,'vehicle',r.vehicle) end,
    'events',coalesce((select jsonb_agg(jsonb_build_object('status',e.status,'note',e.note,'created_at',e.created_at) order by e.created_at)
      from public.delivery_events e where e.delivery_id=d.id and e.visible_to_customer),'[]'::jsonb),
    'messages',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'sender_kind',m.sender_kind,'sender_label',m.sender_label,'body',m.body,'callback_phone',m.callback_phone,'created_at',m.created_at) order by m.created_at)
      from public.delivery_messages m where m.delivery_id=d.id),'[]'::jsonb),
    'arrival_notice', (select jsonb_build_object('created_at',n.created_at) from public.delivery_arrival_notices n where n.delivery_id=d.id)
  ) into result
  from public.deliveries d left join public.riders r on r.id=d.rider_id
  where upper(d.reference)=upper(trim(p_reference)) and d.tracking_token=p_token;
  return result;
end $$;
revoke all on function public.customer_delivery_portal(text,uuid) from public;
grant execute on function public.customer_delivery_portal(text,uuid) to anon,authenticated;

create or replace function public.send_customer_delivery_message(p_reference text,p_token uuid,p_body text,p_callback_phone text default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare d_id uuid; sender text; new_message uuid;
begin
  if length(trim(coalesce(p_body,''))) not between 1 and 2000 then raise exception 'Message must be 1 to 2000 characters.'; end if;
  select id,customer_name into d_id,sender from public.deliveries
    where upper(reference)=upper(trim(p_reference)) and tracking_token=p_token;
  if d_id is null then raise exception 'Tracking link is invalid.'; end if;
  insert into public.delivery_messages(delivery_id,sender_kind,sender_label,body,callback_phone)
  values(d_id,'customer',left(sender,120),trim(p_body),nullif(left(trim(coalesce(p_callback_phone,'')),40),''))
  returning id into new_message;
  return new_message;
end $$;
revoke all on function public.send_customer_delivery_message(text,uuid,text,text) from public;
grant execute on function public.send_customer_delivery_message(text,uuid,text,text) to anon,authenticated;

create or replace function public.staff_send_delivery_message(p_delivery_id uuid,p_body text)
returns uuid language plpgsql security definer set search_path=public,auth as $$
declare d public.deliveries%rowtype; author text; kind text; new_message uuid;
begin
  if length(trim(coalesce(p_body,''))) not between 1 and 2000 then raise exception 'Message must be 1 to 2000 characters.'; end if;
  if not public.has_staff_role(array['owner','admin','dispatch','rider']::public.staff_role[]) then raise exception 'Staff access required.'; end if;
  select * into d from public.deliveries where id=p_delivery_id;
  if not found then raise exception 'Delivery not found.'; end if;
  if public.has_staff_role(array['rider']::public.staff_role[]) and not exists(select 1 from public.riders r where r.id=d.rider_id and r.profile_id=auth.uid()) then raise exception 'Riders can only message on their assigned deliveries.'; end if;
  select full_name into author from public.profiles where id=auth.uid();
  kind:=case when public.has_staff_role(array['rider']::public.staff_role[]) then 'rider' else 'staff' end;
  insert into public.delivery_messages(delivery_id,sender_kind,sender_user_id,sender_label,body)
  values(d.id,kind,auth.uid(),coalesce(nullif(author,''),kind),trim(p_body)) returning id into new_message;
  return new_message;
end $$;
revoke all on function public.staff_send_delivery_message(uuid,text) from public;
grant execute on function public.staff_send_delivery_message(uuid,text) to authenticated;

create or replace function public.business_create_delivery(
 p_business_id uuid,p_recipient_name text,p_recipient_phone text,p_pickup text,p_dropoff text,
 p_service text,p_package_type text,p_package_details text,p_scheduled_at timestamptz
) returns jsonb language plpgsql security definer set search_path=public as $$
declare d public.deliveries%rowtype;
begin
 if not public.has_business_access(p_business_id,array['owner','booker']::public.business_member_role[]) then raise exception 'Active approved business account required.'; end if;
 if length(trim(p_recipient_name)) not between 2 and 120 or length(trim(p_recipient_phone)) not between 5 and 40
   or length(trim(p_pickup)) not between 2 and 240 or length(trim(p_dropoff)) not between 2 and 240 then raise exception 'Check the recipient and route details.'; end if;
 insert into public.deliveries(business_id,customer_name,customer_phone,customer_email,recipient_name,recipient_phone,pickup,dropoff,service,package_type,package_details,scheduled_at,source,created_by)
 select b.id,b.company_name,b.contact_phone,u.email,trim(p_recipient_name),trim(p_recipient_phone),trim(p_pickup),trim(p_dropoff),left(p_service,100),left(p_package_type,100),left(coalesce(p_package_details,''),2000),p_scheduled_at,'business_portal',auth.uid()
 from public.business_accounts b join auth.users u on u.id=b.owner_user_id where b.id=p_business_id
 returning * into d;
 return jsonb_build_object('id',d.id,'reference',d.reference,'tracking_token',d.tracking_token,'status',d.status);
end $$;
revoke all on function public.business_create_delivery(uuid,text,text,text,text,text,text,text,timestamptz) from public;
grant execute on function public.business_create_delivery(uuid,text,text,text,text,text,text,text,timestamptz) to authenticated;

create or replace function public.send_business_delivery_message(p_delivery_id uuid,p_body text,p_callback_phone text default null)
returns uuid language plpgsql security definer set search_path=public as $$
declare d public.deliveries%rowtype; company text; new_message uuid;
begin
 if length(trim(coalesce(p_body,''))) not between 1 and 2000 then raise exception 'Message must be 1 to 2000 characters.'; end if;
 select * into d from public.deliveries where id=p_delivery_id;
 if not found or not public.has_business_access(d.business_id,array['owner','booker']::public.business_member_role[]) then raise exception 'Delivery not found for this business.'; end if;
 select company_name into company from public.business_accounts where id=d.business_id;
 insert into public.delivery_messages(delivery_id,sender_kind,sender_user_id,sender_label,body,callback_phone)
 values(d.id,'business',auth.uid(),company,trim(p_body),nullif(left(trim(coalesce(p_callback_phone,'')),40),'')) returning id into new_message;
 return new_message;
end $$;
revoke all on function public.send_business_delivery_message(uuid,text,text) from public;
grant execute on function public.send_business_delivery_message(uuid,text,text) to authenticated;

create or replace function public.create_delivered_arrival_notice()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.status='delivered' and old.status is distinct from new.status then
   insert into public.delivery_arrival_notices(delivery_id) values(new.id) on conflict(delivery_id) do nothing;
 end if;
 return new;
end $$;
create trigger delivery_arrival_notice_after_update after update of status on public.deliveries
for each row execute function public.create_delivered_arrival_notice();

create or replace function public.generate_due_recurring_deliveries()
returns integer language plpgsql security definer set search_path=public as $$
declare p public.business_recurring_plans%rowtype; b public.business_accounts%rowtype; created_count integer:=0; next_run timestamptz;
begin
 for p in select * from public.business_recurring_plans where active and next_run_at<=now() order by next_run_at for update skip locked loop
   select * into b from public.business_accounts where id=p.business_id and approval_status='active';
   if not found then continue; end if;
   insert into public.deliveries(business_id,recurring_plan_id,customer_name,customer_phone,customer_email,recipient_name,recipient_phone,pickup,dropoff,service,package_type,package_details,scheduled_at,status,quote_amount,source,created_by)
   select b.id,p.id,b.company_name,b.contact_phone,u.email,p.recipient_name,p.recipient_phone,p.pickup,p.dropoff,p.service,p.package_type,p.package_details,p.next_run_at,
     'requested'::public.delivery_status,
     null,'business_recurring',p.created_by
   from auth.users u where u.id=b.owner_user_id
   on conflict (recurring_plan_id,scheduled_at) do nothing;
   if found then created_count:=created_count+1; end if;
   next_run:=case when p.frequency='weekly' then p.next_run_at+interval '7 days' else p.next_run_at+interval '1 month' end;
   update public.business_recurring_plans set next_run_at=next_run where id=p.id;
 end loop;
 return created_count;
end $$;
revoke all on function public.generate_due_recurring_deliveries() from public;
grant execute on function public.generate_due_recurring_deliveries() to service_role;

alter table public.business_accounts enable row level security;
alter table public.business_members enable row level security;
alter table public.business_recurring_plans enable row level security;
alter table public.delivery_messages enable row level security;
alter table public.delivery_arrival_notices enable row level security;

-- Tighten older staff policies: riders see only their own profile and assigned jobs/messages.
drop policy if exists "staff read profiles" on public.profiles;
create policy "staff read profiles" on public.profiles for select to authenticated using(public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "user reads own profile" on public.profiles for select to authenticated using(id=auth.uid());
drop policy if exists "staff read riders" on public.riders;
create policy "staff read riders" on public.riders for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]));
create policy "rider reads own rider record" on public.riders for select to authenticated using(profile_id=auth.uid());
drop policy if exists "staff view deliveries" on public.deliveries;
create policy "staff view deliveries" on public.deliveries for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]));
create policy "riders view assigned deliveries" on public.deliveries for select to authenticated using(public.has_staff_role(array['rider']::public.staff_role[]) and rider_id in (select id from public.riders where profile_id=auth.uid()));
drop policy if exists "staff view events" on public.delivery_events;
create policy "staff view events" on public.delivery_events for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]));
create policy "riders view assigned delivery events" on public.delivery_events for select to authenticated using(exists(select 1 from public.deliveries d join public.riders r on r.id=d.rider_id where d.id=delivery_id and r.profile_id=auth.uid()));
drop policy if exists "staff record events" on public.delivery_events;
revoke insert on public.delivery_events from authenticated;

create policy "staff read business accounts" on public.business_accounts for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]));
create policy "business owner reads own account" on public.business_accounts for select to authenticated using(owner_user_id=auth.uid() or exists(select 1 from public.business_members m where m.business_id=id and m.user_id=auth.uid() and m.active));
create policy "owners approve business accounts" on public.business_accounts for update to authenticated using(public.has_staff_role(array['owner','admin']::public.staff_role[])) with check(public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "staff read business members" on public.business_members for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]) or user_id=auth.uid() or public.has_business_access(business_id));
create policy "staff read recurring plans" on public.business_recurring_plans for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]));
create policy "business members read own plans" on public.business_recurring_plans for select to authenticated using(public.has_business_access(business_id));
create policy "business owner manages plans" on public.business_recurring_plans for all to authenticated
 using(public.has_business_access(business_id,array['owner','booker']::public.business_member_role[]))
 with check(public.has_business_access(business_id,array['owner','booker']::public.business_member_role[]) and created_by=auth.uid() and agreed_rate is null);
create policy "business users read own deliveries" on public.deliveries for select to authenticated using(business_id is not null and public.has_business_access(business_id));
create policy "business users read own events" on public.delivery_events for select to authenticated using(exists(select 1 from public.deliveries d where d.id=delivery_id and d.business_id is not null and public.has_business_access(d.business_id)));
create policy "staff read delivery messages" on public.delivery_messages for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]));
create policy "rider read assigned delivery messages" on public.delivery_messages for select to authenticated using(exists(select 1 from public.deliveries d join public.riders r on r.id=d.rider_id where d.id=delivery_id and r.profile_id=auth.uid()));
create policy "business read own delivery messages" on public.delivery_messages for select to authenticated using(exists(select 1 from public.deliveries d where d.id=delivery_id and d.business_id is not null and public.has_business_access(d.business_id)));
create policy "staff read arrival notices" on public.delivery_arrival_notices for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]));
create policy "business read own arrival notices" on public.delivery_arrival_notices for select to authenticated using(exists(select 1 from public.deliveries d where d.id=delivery_id and d.business_id is not null and public.has_business_access(d.business_id)));
drop policy if exists "business users can view assigned rider" on public.riders;
create policy "business users can view assigned rider" on public.riders for select to authenticated using(public.business_can_view_assigned_rider(id));

grant select on public.business_accounts,public.business_members,public.business_recurring_plans,public.delivery_messages,public.delivery_arrival_notices to authenticated;
grant insert,update on public.business_recurring_plans to authenticated;
grant update on public.business_accounts to authenticated;
grant select,insert on public.delivery_messages to authenticated;
grant select on public.deliveries,public.delivery_events,public.riders to authenticated;

-- Enable Supabase Cron and process approved recurring delivery plans every five minutes.
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('onphone-generate-recurring-deliveries','*/5 * * * *','select public.generate_due_recurring_deliveries();')
where not exists(select 1 from cron.job where jobname='onphone-generate-recurring-deliveries');


-- ============================================================================
-- CAREERS, BLOG, NEWSLETTER AND STORAGE (content-growth.sql)
-- ============================================================================

-- Careers, editorial publishing and newsletter signup.
-- Apply after schema.sql, security_patch.sql and customer-business-portal.sql.

create table public.career_openings (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 3 and 160),
  location text not null default 'Nairobi',
  employment_type text not null default 'Full-time',
  summary text not null check (length(trim(summary)) between 10 and 500),
  description text not null check (length(trim(description)) between 10 and 12000),
  closes_at date,
  attachment_name text,
  attachment_path text,
  attachment_url text,
  active boolean not null default true,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.blog_posts (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 3 and 180),
  slug text not null unique,
  excerpt text not null check (length(trim(excerpt)) between 10 and 500),
  body text not null check (length(trim(body)) between 20 and 20000),
  cover_path text,
  cover_url text,
  published boolean not null default false,
  published_at timestamptz,
  author_id uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.newsletter_subscribers (
  id uuid primary key default gen_random_uuid(),
  email text not null unique check (email=lower(trim(email)) and email ~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'),
  subscribed_at timestamptz not null default now(),
  source text not null default 'blog'
);

create or replace function public.set_content_updated_at()
returns trigger language plpgsql set search_path=public as $$
begin
  new.updated_at:=now();
  if tg_table_name='blog_posts' and new.published and new.published_at is null then new.published_at:=now(); end if;
  return new;
end $$;
create trigger career_openings_updated before update on public.career_openings for each row execute function public.set_content_updated_at();
create trigger blog_posts_updated before update on public.blog_posts for each row execute function public.set_content_updated_at();

alter table public.career_openings enable row level security;
alter table public.blog_posts enable row level security;
alter table public.newsletter_subscribers enable row level security;

create policy "public read active vacancies" on public.career_openings for select to anon,authenticated
  using(active or public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "owners manage vacancies" on public.career_openings for all to authenticated
  using(public.has_staff_role(array['owner','admin']::public.staff_role[]))
  with check(public.has_staff_role(array['owner','admin']::public.staff_role[]));

create policy "public read published articles" on public.blog_posts for select to anon,authenticated
  using(published or public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "owners manage articles" on public.blog_posts for all to authenticated
  using(public.has_staff_role(array['owner','admin']::public.staff_role[]))
  with check(public.has_staff_role(array['owner','admin']::public.staff_role[]));

create policy "owners read newsletter subscribers" on public.newsletter_subscribers for select to authenticated
  using(public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "owners remove newsletter subscribers" on public.newsletter_subscribers for delete to authenticated
  using(public.has_staff_role(array['owner','admin']::public.staff_role[]));

grant select on public.career_openings,public.blog_posts to anon,authenticated;
grant insert,update,delete on public.career_openings,public.blog_posts to authenticated;
grant select,delete on public.newsletter_subscribers to authenticated;

create or replace function public.subscribe_to_newsletter(p_email text)
returns void language plpgsql security definer set search_path=public as $$
declare normalized_email text:=lower(trim(coalesce(p_email,'')));
begin
  if length(normalized_email)>320 or normalized_email !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$' then
    raise exception 'Enter a valid email address.';
  end if;
  insert into public.newsletter_subscribers(email,source) values(normalized_email,'blog')
  on conflict(email) do nothing;
end $$;
revoke all on function public.subscribe_to_newsletter(text) from public;
grant execute on function public.subscribe_to_newsletter(text) to anon,authenticated;

-- Public images and vacancy documents. Staff roles can upload and remove files.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('onphone-public-files','onphone-public-files',true,10485760,
  array['image/jpeg','image/png','image/webp','application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict(id) do update set public=true,file_size_limit=10485760,
  allowed_mime_types=excluded.allowed_mime_types;

create policy "public read OnPhone publication files" on storage.objects for select to anon,authenticated
  using(bucket_id='onphone-public-files');
create policy "owners upload OnPhone publication files" on storage.objects for insert to authenticated
  with check(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "owners update OnPhone publication files" on storage.objects for update to authenticated
  using(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]))
  with check(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "owners delete OnPhone publication files" on storage.objects for delete to authenticated
  using(bucket_id='onphone-public-files' and public.has_staff_role(array['owner','admin']::public.staff_role[]));


-- Refresh the API schema cache so new tables/functions are visible to the website.
notify pgrst, 'reload schema';


-- ============================================================================
-- INDIVIDUAL CUSTOMER ACCOUNTS (customer-accounts.sql)
-- ============================================================================

create table if not exists public.customer_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null check(length(trim(full_name)) between 2 and 120),
  phone text not null check(length(trim(phone)) between 5 and 40),
  created_at timestamptz not null default now()
);

alter table public.deliveries
  add column if not exists customer_user_id uuid references auth.users(id) on delete set null;
create index if not exists deliveries_customer_user_created_idx
  on public.deliveries(customer_user_id, created_at desc)
  where customer_user_id is not null;

alter table public.customer_accounts enable row level security;
drop policy if exists "individual customer reads own account" on public.customer_accounts;
create policy "individual customer reads own account"
  on public.customer_accounts for select to authenticated
  using(user_id=auth.uid());
grant select on public.customer_accounts to authenticated;

drop policy if exists "individual customer reads own deliveries" on public.deliveries;
create policy "individual customer reads own deliveries"
  on public.deliveries for select to authenticated
  using(customer_user_id=auth.uid());
drop policy if exists "individual customer reads own delivery events" on public.delivery_events;
create policy "individual customer reads own delivery events"
  on public.delivery_events for select to authenticated
  using(exists(
    select 1 from public.deliveries d
    where d.id=delivery_id and d.customer_user_id=auth.uid()
  ));
drop policy if exists "individual customer reads own delivery messages" on public.delivery_messages;
create policy "individual customer reads own delivery messages"
  on public.delivery_messages for select to authenticated
  using(exists(
    select 1 from public.deliveries d
    where d.id=delivery_id and d.customer_user_id=auth.uid()
  ));
create or replace function public.customer_can_view_assigned_rider(p_rider_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from public.deliveries d
    where d.rider_id = p_rider_id
      and d.customer_user_id = auth.uid()
  );
$$;
revoke all on function public.customer_can_view_assigned_rider(uuid) from public, anon;
grant execute on function public.customer_can_view_assigned_rider(uuid) to authenticated;

drop policy if exists "individual customer views assigned rider" on public.riders;
create policy "individual customer views assigned rider"
  on public.riders for select to authenticated
  using(public.customer_can_view_assigned_rider(id));

create or replace function public.handle_individual_customer_signup()
returns trigger language plpgsql security definer set search_path=public,auth as $$
declare customer_name text; customer_phone text;
begin
  if new.raw_user_meta_data->>'account_type'='onphone_individual' then
    customer_name:=trim(coalesce(new.raw_user_meta_data->>'full_name',''));
    customer_phone:=trim(coalesce(new.raw_user_meta_data->>'phone',''));
    if length(customer_name) not between 2 and 120 or length(customer_phone) not between 5 and 40 then
      raise exception 'A valid customer name and phone number are required.';
    end if;
    insert into public.customer_accounts(user_id,full_name,phone)
    values(new.id,customer_name,customer_phone);
  end if;
  return new;
end $$;
drop trigger if exists on_individual_customer_signup on auth.users;
create trigger on_individual_customer_signup after insert on auth.users
for each row execute function public.handle_individual_customer_signup();

create or replace function public.request_delivery_with_callback(
 p_customer_name text,p_customer_phone text,p_customer_email text,p_recipient_name text,p_recipient_phone text,
 p_pickup text,p_dropoff text,p_service text,p_package_type text,p_package_details text,p_scheduled_at timestamptz,
 p_rider_callback_phone text
) returns table(reference text,tracking_token uuid)
language plpgsql security definer set search_path=public as $$
declare new_id uuid; new_ref text; new_token uuid; linked_customer uuid;
begin
 if length(trim(p_customer_name)) not between 2 and 120 or length(trim(p_customer_phone)) not between 5 and 40
  or length(trim(p_recipient_name)) not between 2 and 120 or length(trim(p_recipient_phone)) not between 5 and 40
  or length(trim(p_pickup)) not between 2 and 240 or length(trim(p_dropoff)) not between 2 and 240 then
  raise exception 'Please check the required booking details.';
 end if;
 if auth.uid() is not null then
  select user_id into linked_customer
  from public.customer_accounts where user_id=auth.uid();
 end if;
 insert into public.deliveries as d(
  customer_name,customer_phone,customer_email,recipient_name,recipient_phone,pickup,dropoff,service,
  package_type,package_details,scheduled_at,source,customer_user_id,created_by
 )
 values(
  trim(p_customer_name),trim(p_customer_phone),nullif(trim(coalesce(p_customer_email,'')),''),
  trim(p_recipient_name),trim(p_recipient_phone),trim(p_pickup),trim(p_dropoff),
  left(coalesce(p_service,'Bike Rapid'),100),left(coalesce(p_package_type,'Other'),100),
  left(coalesce(p_package_details,''),2000),p_scheduled_at,'website',linked_customer,linked_customer
 )
 returning d.id,d.reference,d.tracking_token into new_id,new_ref,new_token;
 if nullif(trim(coalesce(p_rider_callback_phone,'')),'') is not null then
  insert into public.delivery_messages(delivery_id,sender_kind,sender_label,body,callback_phone)
  values(new_id,'customer',left(trim(p_customer_name),120),'Please call this additional number if needed.',left(trim(p_rider_callback_phone),40));
 end if;
 return query select new_ref,new_token;
end $$;
revoke all on function public.request_delivery_with_callback(text,text,text,text,text,text,text,text,text,text,timestamptz,text) from public;
grant execute on function public.request_delivery_with_callback(text,text,text,text,text,text,text,text,text,text,timestamptz,text) to anon,authenticated;
notify pgrst, 'reload schema';
