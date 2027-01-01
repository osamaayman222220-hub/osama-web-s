-- Rebuilt from the live catalog on 2027-01-02: the sandbox rebuild ate the
-- original commit and its text. This is the definition that is actually running,
-- read back with pg_get_functiondef / pg_get_triggerdef, not retyped.

CREATE OR REPLACE FUNCTION public.purge_stale_presence()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_deleted integer;
begin
  delete from public.provider_presence
   where updated_at < now() - interval '24 hours'
     and on_duty = false;   -- ← السطر الجديد
  get diagnostics v_deleted = row_count;
  return v_deleted;
end;
$function$
;

select cron.schedule('purge-presence', '41 3 * * *', 'select public.purge_stale_presence();');
