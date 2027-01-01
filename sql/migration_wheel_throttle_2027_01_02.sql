-- Rebuilt from the live catalog on 2027-01-02: the sandbox rebuild ate the
-- original commit and its text. This is the definition that is actually running,
-- read back with pg_get_functiondef / pg_get_triggerdef, not retyped.

CREATE OR REPLACE FUNCTION public.wheel_claim_throttle()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_cap int;
  v_cnt int;
begin
  select coalesce((value::text)::int, 20) into v_cap
    from public.platform_settings where key = 'wheel_claim_hourly_cap';
  v_cap := coalesce(v_cap, 20);

  select count(*) into v_cnt from public.wheel_spins where spun_at > now() - interval '1 hour';
  if v_cnt >= v_cap then
    raise exception 'المحاولات كتير دلوقتي. جرّب بعد شوية.' using errcode = 'P0001';
  end if;
  return new;
end;
$function$
;

drop trigger if exists trg_wheel_claim_throttle on public.wheel_spins;
CREATE TRIGGER trg_wheel_claim_throttle BEFORE INSERT ON public.wheel_spins FOR EACH ROW EXECUTE FUNCTION wheel_claim_throttle();
