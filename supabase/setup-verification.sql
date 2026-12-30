-- Read-only audit of the Supabase objects used by the live website.
with required_tables(name) as (
  values
    ('public.profiles'),('public.riders'),('public.deliveries'),('public.delivery_events'),('public.expenses'),
    ('public.business_accounts'),('public.business_members'),('public.business_recurring_plans'),
    ('public.delivery_messages'),('public.delivery_arrival_notices'),('public.delivery_rider_locations'),('public.customer_accounts'),('public.career_openings'),
    ('public.blog_posts'),('public.newsletter_subscribers')
), table_checks as (
  select 'table'::text as object_type,name,
    case when to_regclass(name) is null then 'MISSING' else 'OK' end as result
  from required_tables
), required_columns(table_name,column_name) as (
  values ('deliveries','customer_user_id')
), column_checks as (
  select 'column'::text as object_type,table_name||'.'||column_name as name,
    case when exists(
      select 1 from information_schema.columns c
      where c.table_schema='public' and c.table_name=required_columns.table_name and c.column_name=required_columns.column_name
    ) then 'OK' else 'MISSING' end as result
  from required_columns
), required_functions(signature) as (
  values
    ('public.has_staff_role(public.staff_role[])'),
    ('public.track_delivery(text,uuid)'),
    ('public.request_delivery(text,text,text,text,text,text,text,text,text,text,timestamp with time zone)'),
    ('public.request_delivery_with_callback(text,text,text,text,text,text,text,text,text,text,timestamp with time zone,text)'),
    ('public.customer_delivery_portal(text,uuid)'),
    ('public.send_customer_delivery_message(text,uuid,text,text)'),
    ('public.staff_send_delivery_message(uuid,text)'),
    ('public.business_create_delivery(uuid,text,text,text,text,text,text,text,timestamp with time zone)'),
    ('public.send_business_delivery_message(uuid,text,text)'),
    ('public.update_rider_delivery_location(uuid,double precision,double precision,double precision)'),
    ('public.clear_rider_delivery_location(uuid)'),
    ('public.customer_delivery_location(text,uuid)'),
    ('public.subscribe_to_newsletter(text)'),
    ('public.record_delivery_payment(uuid,numeric)'),
    ('public.update_delivery_status(uuid,public.delivery_status)'),
    ('public.generate_due_recurring_deliveries()')
), function_checks as (
  select 'function'::text as object_type,signature as name,
    case when to_regprocedure(signature) is null then 'MISSING' else 'OK' end as result
  from required_functions
)
select object_type,name,result from table_checks
union all select object_type,name,result from column_checks
union all select object_type,name,result from function_checks
union all select 'storage bucket','onphone-public-files',
  case when exists(select 1 from storage.buckets where id='onphone-public-files' and public) then 'OK' else 'MISSING' end
order by object_type,name;
