 -- Demo staff profile seed for Supabase SQL Editor.
-- IMPORTANT: first create these five users in Authentication > Users.
-- They can be added with temporary passwords for testing; no password is stored here.
-- If you use different email addresses, edit the values below to match exactly.

begin;

do $$
declare missing_emails text;
begin
  select string_agg(expected.email, ', ' order by expected.email)
    into missing_emails
  from (values
    ('demo.owner@example.test'),
    ('demo.admin@example.test'),
    ('demo.dispatch@example.test'),
    ('demo.rider@example.test'),
    ('demo.finance@example.test')
  ) as expected(email)
  where not exists (
    select 1 from auth.users u where lower(u.email) = expected.email
  );

  if missing_emails is not null then
    raise exception 'Create these demo users in Supabase Authentication > Users first, or edit the email list in demo-staff.sql: %', missing_emails;
  end if;
end $$;

insert into public.profiles (id, full_name, phone, role, active)
select u.id, demo.full_name, demo.phone, demo.role::public.staff_role, true
from (values
  ('demo.owner@example.test',    'Demo Owner',          '+254700000201', 'owner'),
  ('demo.admin@example.test',    'Demo Administrator',  '+254700000202', 'admin'),
  ('demo.dispatch@example.test', 'Demo Dispatcher',     '+254700000203', 'dispatch'),
  ('demo.rider@example.test',    'Demo Rider',          '+254700000204', 'rider'),
  ('demo.finance@example.test',  'Demo Finance',        '+254700000205', 'finance')
) as demo(email, full_name, phone, role)
join auth.users u on lower(u.email) = demo.email
on conflict (id) do update set
  full_name = excluded.full_name,
  phone = excluded.phone,
  role = excluded.role,
  active = true;

insert into public.riders (name, phone, email, vehicle, profile_id, active)
select 'Demo Rider', '+254700000204', 'demo.rider@example.test', 'Motorbike', p.id, true
from public.profiles p
join auth.users u on u.id = p.id
where lower(u.email) = 'demo.rider@example.test'
on conflict (profile_id) do update set
  name = excluded.name,
  phone = excluded.phone,
  email = excluded.email,
  vehicle = excluded.vehicle,
  active = true;

-- Add three fictional jobs so each dashboard has something to display.
insert into public.deliveries (
  reference, customer_name, customer_phone, recipient_name, recipient_phone,
  pickup, dropoff, service, package_type, package_details, status, rider_id,
  quote_amount, payment_status, amount_paid, source, internal_notes, delivered_at, created_by
)
select demo.reference, demo.customer_name, '+254700000000', demo.recipient_name, '+254700000000',
       demo.pickup, demo.dropoff, 'Bike Rapid', 'Small parcel', 'Fictional demo parcel',
       demo.status::public.delivery_status,
       case when demo.status in ('assigned','delivered') then rider.id else null end,
       demo.quote_amount, demo.payment_status::public.payment_status, demo.amount_paid,
       'demo_seed', 'Fictional training record; no customer contact or delivery is expected.',
       case when demo.status = 'delivered' then now() else null end,
       (select id from public.profiles where role = 'dispatch' order by created_at limit 1)
from (values
  ('DEMO-OP-0001', 'Sample Customer One', 'Sample Recipient One', 'Westlands', 'Nairobi CBD', 'requested', 0::numeric, 'unpaid', 0::numeric),
  ('DEMO-OP-0002', 'Sample Customer Two', 'Sample Recipient Two', 'Kilimani', 'Upper Hill', 'assigned', 650::numeric, 'unpaid', 0::numeric),
  ('DEMO-OP-0003', 'Sample Customer Three', 'Sample Recipient Three', 'Parklands', 'CBD', 'delivered', 800::numeric, 'paid', 800::numeric)
) as demo(reference, customer_name, recipient_name, pickup, dropoff, status, quote_amount, payment_status, amount_paid)
left join public.riders rider on rider.profile_id = (select id from public.profiles where role = 'rider' order by created_at limit 1)
on conflict (reference) do update set
  customer_name = excluded.customer_name,
  pickup = excluded.pickup,
  dropoff = excluded.dropoff,
  status = excluded.status,
  rider_id = excluded.rider_id,
  quote_amount = excluded.quote_amount,
  payment_status = excluded.payment_status,
  amount_paid = excluded.amount_paid,
  internal_notes = excluded.internal_notes,
  delivered_at = excluded.delivered_at;

commit;

-- Verify the demo profiles and rider link were created.
select p.full_name, p.role, p.active, u.email,
       (r.id is not null) as has_rider_record
from public.profiles p
join auth.users u on u.id = p.id
left join public.riders r on r.profile_id = p.id
where lower(u.email) in (
  'demo.owner@example.test',
  'demo.admin@example.test',
  'demo.dispatch@example.test',
  'demo.rider@example.test',
  'demo.finance@example.test'
)
order by p.role;

-- Fictional delivery references and private tokens for testing track.html.
select reference, status, tracking_token
from public.deliveries
where reference in ('DEMO-OP-0001', 'DEMO-OP-0002', 'DEMO-OP-0003')
order by reference;
