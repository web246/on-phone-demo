-- Removes the single public booking created to verify this project.
-- The delivery_events row is removed by ON DELETE CASCADE.
delete from public.deliveries
where reference = 'OP-F1B10F933F7C'
  and customer_name = 'Codex verification (test)';
