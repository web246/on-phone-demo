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
