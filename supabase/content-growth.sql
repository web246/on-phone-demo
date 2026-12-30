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
