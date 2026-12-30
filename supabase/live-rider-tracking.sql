-- Live, opt-in rider location sharing for active deliveries.
-- Apply after schema.sql, customer-business-portal.sql, and customer-accounts.sql.

create table if not exists public.delivery_rider_locations (
  delivery_id uuid primary key references public.deliveries(id) on delete cascade,
  rider_id uuid not null references public.riders(id) on delete cascade,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  accuracy_m double precision check (accuracy_m is null or accuracy_m between 0 and 10000),
  captured_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.delivery_rider_locations enable row level security;
revoke all on public.delivery_rider_locations from anon, authenticated;

create or replace function public.clear_inactive_delivery_location()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status in ('delivered','failed','cancelled')
     or old.rider_id is distinct from new.rider_id then
    delete from public.delivery_rider_locations
    where delivery_id = new.id;
  end if;
  return new;
end
$$;

drop trigger if exists clear_inactive_delivery_location_after_update on public.deliveries;
create trigger clear_inactive_delivery_location_after_update
after update of status, rider_id on public.deliveries
for each row execute function public.clear_inactive_delivery_location();

create or replace function public.update_rider_delivery_location(
  p_delivery_id uuid,
  p_lat double precision,
  p_lng double precision,
  p_accuracy_m double precision default null
) returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare assigned_rider uuid;
begin
  if not public.has_staff_role(array['rider']::public.staff_role[]) then
    raise exception 'Rider access required.';
  end if;
  if p_lat is null or p_lat not between -90 and 90
     or p_lng is null or p_lng not between -180 and 180
     or (p_accuracy_m is not null and p_accuracy_m not between 0 and 10000) then
    raise exception 'Location coordinates are invalid.';
  end if;

  select r.id into assigned_rider
  from public.deliveries d
  join public.riders r on r.id = d.rider_id
  where d.id = p_delivery_id
    and r.profile_id = auth.uid()
    and r.active
    and d.status in ('assigned','collected','in_transit');
  if assigned_rider is null then
    raise exception 'Location can only be shared for your active assigned delivery.';
  end if;

  insert into public.delivery_rider_locations(
    delivery_id,rider_id,latitude,longitude,accuracy_m,captured_at,updated_at
  ) values (
    p_delivery_id,assigned_rider,p_lat,p_lng,p_accuracy_m,now(),now()
  )
  on conflict (delivery_id) do update set
    rider_id = excluded.rider_id,
    latitude = excluded.latitude,
    longitude = excluded.longitude,
    accuracy_m = excluded.accuracy_m,
    captured_at = excluded.captured_at,
    updated_at = excluded.updated_at
  where public.delivery_rider_locations.updated_at <= now() - interval '5 seconds'
     or public.delivery_rider_locations.rider_id is distinct from excluded.rider_id;
end
$$;

create or replace function public.clear_rider_delivery_location(p_delivery_id uuid)
returns void
language plpgsql
security definer
set search_path = public, auth
as $$
declare assigned_rider uuid;
begin
  select rider_id into assigned_rider
  from public.deliveries
  where id = p_delivery_id;
  if assigned_rider is null then
    raise exception 'Delivery not found or no rider is assigned.';
  end if;
  if not (
    public.has_staff_role(array['owner','admin','dispatch']::public.staff_role[])
    or (
      public.has_staff_role(array['rider']::public.staff_role[])
      and exists (
        select 1 from public.riders r
        where r.id = assigned_rider and r.profile_id = auth.uid()
      )
    )
  ) then
    raise exception 'You cannot stop location sharing for this delivery.';
  end if;
  delete from public.delivery_rider_locations
  where delivery_id = p_delivery_id;
end
$$;

create or replace function public.customer_delivery_location(p_reference text,p_token uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'latitude',l.latitude,
    'longitude',l.longitude,
    'accuracy_m',l.accuracy_m,
    'captured_at',l.captured_at
  )
  from public.deliveries d
  join public.delivery_rider_locations l
    on l.delivery_id = d.id and l.rider_id = d.rider_id
  where upper(d.reference) = upper(trim(p_reference))
    and d.tracking_token = p_token
    and d.status in ('assigned','collected','in_transit')
    and l.updated_at > now() - interval '60 seconds'
$$;

revoke all on function public.update_rider_delivery_location(uuid,double precision,double precision,double precision) from public;
revoke all on function public.clear_rider_delivery_location(uuid) from public;
revoke all on function public.customer_delivery_location(text,uuid) from public;
grant execute on function public.update_rider_delivery_location(uuid,double precision,double precision,double precision) to authenticated;
grant execute on function public.clear_rider_delivery_location(uuid) to authenticated;
grant execute on function public.customer_delivery_location(text,uuid) to anon,authenticated;

notify pgrst, 'reload schema';
