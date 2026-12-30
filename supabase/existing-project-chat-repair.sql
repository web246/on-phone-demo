-- Repair the current On-Phone Supabase project.
-- Run once or rerun safely in Supabase SQL Editor as the postgres/database owner.
-- This expects schema.sql and upgrade-existing-project.sql to have been applied.

begin;

-- Individual customer accounts and private delivery-history links.
create table if not exists public.customer_accounts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null check (length(trim(full_name)) between 2 and 120),
  phone text not null check (length(trim(phone)) between 5 and 40),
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
  using (user_id = auth.uid());
grant select on public.customer_accounts to authenticated;

drop policy if exists "individual customer reads own deliveries" on public.deliveries;
create policy "individual customer reads own deliveries"
  on public.deliveries for select to authenticated
  using (customer_user_id = auth.uid());

drop policy if exists "individual customer reads own delivery events" on public.delivery_events;
create policy "individual customer reads own delivery events"
  on public.delivery_events for select to authenticated
  using (exists (
    select 1 from public.deliveries d
    where d.id = delivery_id and d.customer_user_id = auth.uid()
  ));

drop policy if exists "individual customer reads own delivery messages" on public.delivery_messages;
create policy "individual customer reads own delivery messages"
  on public.delivery_messages for select to authenticated
  using (exists (
    select 1 from public.deliveries d
    where d.id = delivery_id and d.customer_user_id = auth.uid()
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
  using (public.customer_can_view_assigned_rider(id));

create or replace function public.has_business_access(
  p_business_id uuid,
  allowed public.business_member_role[] default array['owner', 'booker', 'viewer']::public.business_member_role[]
)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1
    from public.business_members m
    join public.business_accounts b on b.id = m.business_id
    where m.business_id = p_business_id
      and m.user_id = auth.uid()
      and m.active
      and m.role = any(allowed)
      and b.approval_status = 'active'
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

drop policy if exists "business users can view assigned rider" on public.riders;
create policy "business users can view assigned rider"
  on public.riders for select to authenticated
  using (public.business_can_view_assigned_rider(id));


create or replace function public.handle_individual_customer_signup()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  customer_name text;
  customer_phone text;
begin
  if new.raw_user_meta_data->>'account_type' = 'onphone_individual' then
    customer_name := trim(coalesce(new.raw_user_meta_data->>'full_name', ''));
    customer_phone := trim(coalesce(new.raw_user_meta_data->>'phone', ''));
    if length(customer_name) not between 2 and 120
      or length(customer_phone) not between 5 and 40 then
      raise exception 'A valid customer name and phone number are required.';
    end if;
    insert into public.customer_accounts(user_id, full_name, phone)
    values (new.id, customer_name, customer_phone);
  end if;
  return new;
end
$$;

drop trigger if exists on_individual_customer_signup on auth.users;
create trigger on_individual_customer_signup
  after insert on auth.users
  for each row execute function public.handle_individual_customer_signup();

-- Ensure the shared customer / dispatch / rider / business message table exists.
create table if not exists public.delivery_messages (
  id uuid primary key default gen_random_uuid(),
  delivery_id uuid not null references public.deliveries(id) on delete cascade,
  sender_kind text not null check (sender_kind in ('customer', 'rider', 'staff', 'business')),
  sender_user_id uuid references auth.users(id) on delete set null,
  sender_label text not null,
  body text not null check (length(trim(body)) between 1 and 2000),
  callback_phone text,
  created_at timestamptz not null default now()
);

create index if not exists delivery_messages_delivery_created_idx
  on public.delivery_messages(delivery_id, created_at);
alter table public.delivery_messages enable row level security;
grant select, insert on public.delivery_messages to authenticated;

drop policy if exists "staff read delivery messages" on public.delivery_messages;
create policy "staff read delivery messages"
  on public.delivery_messages for select to authenticated
  using (public.has_staff_role(array['owner', 'admin', 'dispatch', 'finance']::public.staff_role[]));

drop policy if exists "rider read assigned delivery messages" on public.delivery_messages;
create policy "rider read assigned delivery messages"
  on public.delivery_messages for select to authenticated
  using (exists (
    select 1 from public.deliveries d
    join public.riders r on r.id = d.rider_id
    where d.id = delivery_id and r.profile_id = auth.uid()
  ));

drop policy if exists "business read own delivery messages" on public.delivery_messages;
create policy "business read own delivery messages"
  on public.delivery_messages for select to authenticated
  using (exists (
    select 1 from public.deliveries d
    where d.id = delivery_id
      and d.business_id is not null
      and public.has_business_access(d.business_id)
  ));

create or replace function public.customer_delivery_portal(p_reference text, p_token uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  result jsonb;
begin
  select jsonb_build_object(
    'reference', d.reference,
    'status', d.status,
    'pickup', d.pickup,
    'dropoff', d.dropoff,
    'service', d.service,
    'package_type', d.package_type,
    'scheduled_at', d.scheduled_at,
    'created_at', d.created_at,
    'updated_at', d.updated_at,
    'rider', case when r.id is null then null
      else jsonb_build_object('name', r.name, 'phone', r.phone, 'vehicle', r.vehicle)
      end,
    'events', coalesce((
      select jsonb_agg(jsonb_build_object(
        'status', e.status, 'note', e.note, 'created_at', e.created_at
      ) order by e.created_at)
      from public.delivery_events e
      where e.delivery_id = d.id and e.visible_to_customer
    ), '[]'::jsonb),
    'messages', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'sender_kind', m.sender_kind, 'sender_label', m.sender_label,
        'body', m.body, 'callback_phone', m.callback_phone, 'created_at', m.created_at
      ) order by m.created_at)
      from public.delivery_messages m
      where m.delivery_id = d.id
    ), '[]'::jsonb),
    'arrival_notice', (
      select jsonb_build_object('created_at', n.created_at)
      from public.delivery_arrival_notices n
      where n.delivery_id = d.id
    )
  )
  into result
  from public.deliveries d
  left join public.riders r on r.id = d.rider_id
  where upper(d.reference) = upper(trim(p_reference))
    and d.tracking_token = p_token;

  return result;
end
$$;

revoke all on function public.customer_delivery_portal(text, uuid) from public;
grant execute on function public.customer_delivery_portal(text, uuid) to anon, authenticated;

create or replace function public.send_customer_delivery_message(
  p_reference text,
  p_token uuid,
  p_body text,
  p_callback_phone text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_delivery_id uuid;
  sender text;
  new_message uuid;
begin
  if length(trim(coalesce(p_body, ''))) not between 1 and 2000 then
    raise exception 'Message must be 1 to 2000 characters.';
  end if;

  select d.id, d.customer_name
    into v_delivery_id, sender
  from public.deliveries d
  where upper(d.reference) = upper(trim(p_reference))
    and d.tracking_token = p_token;

  if v_delivery_id is null then
    raise exception 'Tracking link is invalid.';
  end if;

  insert into public.delivery_messages(delivery_id, sender_kind, sender_label, body, callback_phone)
  values (
    v_delivery_id,
    'customer',
    left(sender, 120),
    trim(p_body),
    nullif(left(trim(coalesce(p_callback_phone, '')), 40), '')
  )
  returning id into new_message;

  return new_message;
end
$$;

revoke all on function public.send_customer_delivery_message(text, uuid, text, text) from public;
grant execute on function public.send_customer_delivery_message(text, uuid, text, text) to anon, authenticated;

create or replace function public.staff_send_delivery_message(p_delivery_id uuid, p_body text)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  delivery_row public.deliveries%rowtype;
  author text;
  sender_kind text;
  new_message uuid;
begin
  if length(trim(coalesce(p_body, ''))) not between 1 and 2000 then
    raise exception 'Message must be 1 to 2000 characters.';
  end if;
  if not public.has_staff_role(array['owner', 'admin', 'dispatch', 'rider']::public.staff_role[]) then
    raise exception 'Staff access required.';
  end if;

  select * into delivery_row
  from public.deliveries
  where id = p_delivery_id;
  if not found then
    raise exception 'Delivery not found.';
  end if;

  if public.has_staff_role(array['rider']::public.staff_role[])
    and not exists (
      select 1 from public.riders r
      where r.id = delivery_row.rider_id and r.profile_id = auth.uid()
    ) then
    raise exception 'Riders can only message on their assigned deliveries.';
  end if;

  select full_name into author
  from public.profiles
  where id = auth.uid();
  sender_kind := case
    when public.has_staff_role(array['rider']::public.staff_role[]) then 'rider'
    else 'staff'
  end;

  insert into public.delivery_messages(delivery_id, sender_kind, sender_user_id, sender_label, body)
  values (
    delivery_row.id,
    sender_kind,
    auth.uid(),
    coalesce(nullif(author, ''), sender_kind),
    trim(p_body)
  )
  returning id into new_message;

  return new_message;
end
$$;

revoke all on function public.staff_send_delivery_message(uuid, text) from public;
grant execute on function public.staff_send_delivery_message(uuid, text) to authenticated;

create or replace function public.send_business_delivery_message(
  p_delivery_id uuid,
  p_body text,
  p_callback_phone text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  delivery_row public.deliveries%rowtype;
  company text;
  new_message uuid;
begin
  if length(trim(coalesce(p_body, ''))) not between 1 and 2000 then
    raise exception 'Message must be 1 to 2000 characters.';
  end if;

  select * into delivery_row
  from public.deliveries
  where id = p_delivery_id;
  if not found
    or not public.has_business_access(
      delivery_row.business_id,
      array['owner', 'booker']::public.business_member_role[]
    ) then
    raise exception 'Delivery not found for this business.';
  end if;

  select company_name into company
  from public.business_accounts
  where id = delivery_row.business_id;

  insert into public.delivery_messages(
    delivery_id, sender_kind, sender_user_id, sender_label, body, callback_phone
  )
  values (
    delivery_row.id,
    'business',
    auth.uid(),
    company,
    trim(p_body),
    nullif(left(trim(coalesce(p_callback_phone, '')), 40), '')
  )
  returning id into new_message;

  return new_message;
end
$$;

revoke all on function public.send_business_delivery_message(uuid, text, text) from public;
grant execute on function public.send_business_delivery_message(uuid, text, text) to authenticated;

-- Qualify RETURNING columns: reference is also an output parameter of this RPC.
create or replace function public.request_delivery_with_callback(
  p_customer_name text,
  p_customer_phone text,
  p_customer_email text,
  p_recipient_name text,
  p_recipient_phone text,
  p_pickup text,
  p_dropoff text,
  p_service text,
  p_package_type text,
  p_package_details text,
  p_scheduled_at timestamptz,
  p_rider_callback_phone text
)
returns table(reference text, tracking_token uuid)
language plpgsql
security definer
set search_path = public
as $$
declare
  new_id uuid;
  new_ref text;
  new_token uuid;
  linked_customer uuid;
begin
  if length(trim(p_customer_name)) not between 2 and 120
    or length(trim(p_customer_phone)) not between 5 and 40
    or length(trim(p_recipient_name)) not between 2 and 120
    or length(trim(p_recipient_phone)) not between 5 and 40
    or length(trim(p_pickup)) not between 2 and 240
    or length(trim(p_dropoff)) not between 2 and 240 then
    raise exception 'Please check the required booking details.';
  end if;

  if auth.uid() is not null then
    select ca.user_id into linked_customer
    from public.customer_accounts ca
    where ca.user_id = auth.uid();
  end if;

  insert into public.deliveries as d (
    customer_name, customer_phone, customer_email, recipient_name, recipient_phone,
    pickup, dropoff, service, package_type, package_details, scheduled_at,
    source, customer_user_id, created_by
  )
  values (
    trim(p_customer_name),
    trim(p_customer_phone),
    nullif(trim(coalesce(p_customer_email, '')), ''),
    trim(p_recipient_name),
    trim(p_recipient_phone),
    trim(p_pickup),
    trim(p_dropoff),
    left(coalesce(p_service, 'Bike Rapid'), 100),
    left(coalesce(p_package_type, 'Other'), 100),
    left(coalesce(p_package_details, ''), 2000),
    p_scheduled_at,
    'website',
    linked_customer,
    linked_customer
  )
  returning d.id, d.reference, d.tracking_token
  into new_id, new_ref, new_token;

  if nullif(trim(coalesce(p_rider_callback_phone, '')), '') is not null then
    insert into public.delivery_messages(
      delivery_id, sender_kind, sender_label, body, callback_phone
    )
    values (
      new_id,
      'customer',
      left(trim(p_customer_name), 120),
      'Please call this additional number if needed.',
      left(trim(p_rider_callback_phone), 40)
    );
  end if;

  return query select new_ref, new_token;
end
$$;

revoke all on function public.request_delivery_with_callback(
  text, text, text, text, text, text, text, text, text, text, timestamptz, text
) from public;
grant execute on function public.request_delivery_with_callback(
  text, text, text, text, text, text, text, text, text, text, timestamptz, text
) to anon, authenticated;

-- Public media is limited to publication assets; upload/delete remains owner/admin-only.
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values (
  'onphone-public-files',
  'onphone-public-files',
  true,
  10485760,
  array[
    'image/jpeg',
    'image/png',
    'image/webp',
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
  ]
)
on conflict (id) do update
set public = true,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "public read OnPhone publication files" on storage.objects;
create policy "public read OnPhone publication files"
  on storage.objects for select to anon, authenticated
  using (bucket_id = 'onphone-public-files');

drop policy if exists "owners upload OnPhone publication files" on storage.objects;
create policy "owners upload OnPhone publication files"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'onphone-public-files'
    and public.has_staff_role(array['owner', 'admin']::public.staff_role[])
  );

drop policy if exists "owners update OnPhone publication files" on storage.objects;
create policy "owners update OnPhone publication files"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'onphone-public-files'
    and public.has_staff_role(array['owner', 'admin']::public.staff_role[])
  )
  with check (
    bucket_id = 'onphone-public-files'
    and public.has_staff_role(array['owner', 'admin']::public.staff_role[])
  );

drop policy if exists "owners delete OnPhone publication files" on storage.objects;
create policy "owners delete OnPhone publication files"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'onphone-public-files'
    and public.has_staff_role(array['owner', 'admin']::public.staff_role[])
  );

notify pgrst, 'reload schema';
commit;
