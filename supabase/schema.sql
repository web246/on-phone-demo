-- On-Phone Express operations system. Run in Supabase SQL Editor.
create type public.staff_role as enum ('owner','admin','dispatch','rider','finance');
create type public.delivery_status as enum ('requested','quoted','confirmed','assigned','collected','in_transit','delivered','failed','cancelled');
create type public.payment_status as enum ('unpaid','partial','paid','invoiced','refunded');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '', phone text, role public.staff_role not null default 'dispatch',
  active boolean not null default true, created_at timestamptz not null default now()
);
create table public.riders (
  id uuid primary key default gen_random_uuid(), name text not null, phone text not null,
  email text, vehicle text, profile_id uuid unique references public.profiles(id) on delete set null, active boolean not null default true, notes text,
  created_at timestamptz not null default now()
);
create table public.deliveries (
  id uuid primary key default gen_random_uuid(), reference text not null unique default ('OP-' || upper(substr(replace(gen_random_uuid()::text,'-',''),1,12))),
  tracking_token uuid not null unique default gen_random_uuid(), customer_name text not null, customer_phone text not null,
  customer_email text, recipient_name text not null, recipient_phone text not null,
  pickup text not null, dropoff text not null, service text not null default 'Bike Rapid',
  package_type text not null default 'Other', package_details text, scheduled_at timestamptz,
  status public.delivery_status not null default 'requested', rider_id uuid references public.riders(id) on delete set null,
  quote_amount numeric(12,2), currency text not null default 'KES', payment_status public.payment_status not null default 'unpaid',
  amount_paid numeric(12,2) not null default 0, source text not null default 'website', internal_notes text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), delivered_at timestamptz,
  created_by uuid references auth.users(id) on delete set null
);
create table public.delivery_events (
  id bigint generated always as identity primary key, delivery_id uuid not null references public.deliveries(id) on delete cascade,
  status public.delivery_status not null, note text, visible_to_customer boolean not null default true,
  created_by uuid references auth.users(id) on delete set null, created_at timestamptz not null default now()
);
create table public.expenses (
  id uuid primary key default gen_random_uuid(), description text not null, category text not null,
  amount numeric(12,2) not null check(amount >= 0), incurred_on date not null default current_date,
  delivery_id uuid references public.deliveries(id) on delete set null, created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create or replace function public.has_staff_role(allowed public.staff_role[])
returns boolean language sql stable security definer set search_path=public,auth as $$
 select exists(select 1 from public.profiles p where p.id=auth.uid() and p.active and p.role=any(allowed));
$$;
create or replace function public.set_updated_at() returns trigger language plpgsql as $$ begin new.updated_at=now(); if new.status='delivered' and old.status is distinct from new.status then new.delivered_at=now(); end if; return new; end $$;
create trigger deliveries_updated before update on public.deliveries for each row execute function public.set_updated_at();
create or replace function public.log_delivery_event() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if tg_op='INSERT' then insert into public.delivery_events(delivery_id,status,note,created_by) values(new.id,new.status,'Delivery request received',new.created_by);
 elsif old.status is distinct from new.status then
  insert into public.delivery_events(delivery_id,status,note,created_by) values(new.id,new.status,'Status updated',auth.uid());
 end if;
 return new;
end $$;
create trigger deliveries_event after insert or update of status on public.deliveries for each row execute function public.log_delivery_event();

alter table public.profiles enable row level security;
alter table public.riders enable row level security;
alter table public.deliveries enable row level security;
alter table public.delivery_events enable row level security;
alter table public.expenses enable row level security;
create policy "staff read profiles" on public.profiles for select to authenticated using (public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "user reads own profile" on public.profiles for select to authenticated using(id=auth.uid());
create policy "owners manage profiles" on public.profiles for all to authenticated using(public.has_staff_role(array['owner','admin']::public.staff_role[])) with check(public.has_staff_role(array['owner','admin']::public.staff_role[]));
create policy "staff read riders" on public.riders for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]));
create policy "rider reads own rider record" on public.riders for select to authenticated using(profile_id=auth.uid());
create policy "dispatch manage riders" on public.riders for all to authenticated using(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[])) with check(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]));
create policy "staff view deliveries" on public.deliveries for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]));
create policy "riders view assigned deliveries" on public.deliveries for select to authenticated using(public.has_staff_role(array['rider']::public.staff_role[]) and rider_id in (select id from public.riders where profile_id=auth.uid()));
create policy "dispatch manage deliveries" on public.deliveries for update to authenticated using(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[])) with check(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]));
create policy "dispatch create deliveries" on public.deliveries for insert to authenticated with check(public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]));
create policy "staff view events" on public.delivery_events for select to authenticated using(public.has_staff_role(array['owner','admin','dispatch','finance']::public.staff_role[]));
create policy "riders view assigned delivery events" on public.delivery_events for select to authenticated using(exists(select 1 from public.deliveries d join public.riders r on r.id=d.rider_id where d.id=delivery_id and r.profile_id=auth.uid()));
create policy "finance view expenses" on public.expenses for select to authenticated using(public.has_staff_role(array['owner','admin','finance']::public.staff_role[]));
create policy "finance manage expenses" on public.expenses for all to authenticated using(public.has_staff_role(array['owner','admin','finance']::public.staff_role[])) with check(public.has_staff_role(array['owner','admin','finance']::public.staff_role[]));

-- Anonymous tracking reveals only public status milestones for a high-entropy reference + token pair.
create or replace function public.track_delivery(p_reference text,p_token uuid)
returns table(reference text,status public.delivery_status,pickup text,dropoff text,created_at timestamptz,updated_at timestamptz,events jsonb)
language sql stable security definer set search_path=public as $$
 select d.reference,d.status,d.pickup,d.dropoff,d.created_at,d.updated_at,
  coalesce((select jsonb_agg(jsonb_build_object('status',e.status,'note',e.note,'created_at',e.created_at) order by e.created_at)
    from public.delivery_events e where e.delivery_id=d.id and e.visible_to_customer), '[]'::jsonb)
 from public.deliveries d where upper(d.reference)=upper(trim(p_reference)) and d.tracking_token=p_token;
$$;
revoke all on function public.track_delivery(text,uuid) from public;
grant execute on function public.track_delivery(text,uuid) to anon,authenticated;

create or replace function public.request_delivery(
 p_customer_name text,p_customer_phone text,p_customer_email text,p_recipient_name text,p_recipient_phone text,
 p_pickup text,p_dropoff text,p_service text,p_package_type text,p_package_details text,p_scheduled_at timestamptz
) returns table(reference text,tracking_token uuid)
language plpgsql security definer set search_path=public as $$
begin
 if length(trim(p_customer_name)) not between 2 and 120 or length(trim(p_customer_phone)) not between 5 and 40
  or length(trim(p_recipient_name)) not between 2 and 120 or length(trim(p_recipient_phone)) not between 5 and 40
  or length(trim(p_pickup)) not between 2 and 240 or length(trim(p_dropoff)) not between 2 and 240 then
  raise exception 'Please check the required booking details.';
 end if;
 return query insert into public.deliveries(customer_name,customer_phone,customer_email,recipient_name,recipient_phone,pickup,dropoff,service,package_type,package_details,scheduled_at)
 values(trim(p_customer_name),trim(p_customer_phone),nullif(trim(coalesce(p_customer_email,'')),''),trim(p_recipient_name),trim(p_recipient_phone),trim(p_pickup),trim(p_dropoff),left(coalesce(p_service,'Bike Rapid'),100),left(coalesce(p_package_type,'Other'),100),left(coalesce(p_package_details,''),2000),p_scheduled_at)
 returning deliveries.reference,deliveries.tracking_token;
end $$;
revoke all on function public.request_delivery(text,text,text,text,text,text,text,text,text,text,timestamptz) from public;
grant execute on function public.request_delivery(text,text,text,text,text,text,text,text,text,text,timestamptz) to anon,authenticated;

create or replace function public.record_delivery_payment(p_delivery_id uuid,p_amount numeric)
returns void language plpgsql security definer set search_path=public as $$
declare total numeric; already_paid numeric; next_paid numeric;
begin
 if not public.has_staff_role(array['owner','admin','finance']::public.staff_role[]) then raise exception 'Finance access required.'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Payment amount must be greater than zero.'; end if;
 select quote_amount,amount_paid into total,already_paid from public.deliveries where id=p_delivery_id for update;
 if not found then raise exception 'Delivery not found.'; end if;
 next_paid:=already_paid+p_amount;
 update public.deliveries set amount_paid=next_paid,
  payment_status=case when total is not null and next_paid>=total then 'paid'::public.payment_status else 'partial'::public.payment_status end
 where id=p_delivery_id;
end $$;
revoke all on function public.record_delivery_payment(uuid,numeric) from public;
grant execute on function public.record_delivery_payment(uuid,numeric) to authenticated;

create or replace function public.update_delivery_status(p_delivery_id uuid,p_status public.delivery_status)
returns void language plpgsql security definer set search_path=public as $$
declare current_status public.delivery_status; assigned_rider uuid;
begin
 if not public.has_staff_role(array['owner','admin','dispatch','rider']::public.staff_role[]) then raise exception 'Staff access required.'; end if;
 select status,rider_id into current_status,assigned_rider from public.deliveries where id=p_delivery_id for update;
 if not found then raise exception 'Delivery not found.'; end if;
 if public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[]) then
  update public.deliveries set status=p_status where id=p_delivery_id;
 elsif public.has_staff_role(array['rider']::public.staff_role[]) and assigned_rider in (select id from public.riders where profile_id=auth.uid()) then
  if p_status not in ('collected','in_transit','delivered','failed') then raise exception 'Riders can only report collection and delivery progress.'; end if;
  if current_status not in ('assigned','collected','in_transit') then raise exception 'This delivery is not ready for a rider update.'; end if;
  update public.deliveries set status=p_status where id=p_delivery_id;
 else raise exception 'You cannot update this delivery.';
 end if;
end $$;
revoke all on function public.update_delivery_status(uuid,public.delivery_status) from public;
grant execute on function public.update_delivery_status(uuid,public.delivery_status) to authenticated;

grant usage on schema public to anon,authenticated;
grant insert on public.deliveries to authenticated;
grant select on public.deliveries,public.delivery_events,public.riders,public.profiles,public.expenses to authenticated;
grant update on public.deliveries,public.riders to authenticated;
grant insert,update,delete on public.riders,public.profiles,public.expenses to authenticated;
