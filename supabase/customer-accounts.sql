-- Individual customer accounts and private delivery history.
-- Safe to apply after schema.sql and the existing-project upgrade bundle.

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
drop policy if exists "individual customer views assigned rider" on public.riders;
create or replace function public.customer_can_view_assigned_rider(p_rider_id uuid)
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
      and d.customer_user_id = auth.uid()
  );
$$;
revoke all on function public.customer_can_view_assigned_rider(uuid) from public, anon;
grant execute on function public.customer_can_view_assigned_rider(uuid) to authenticated;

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

-- Link public bookings to the signed-in customer only when the account is an individual one.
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
