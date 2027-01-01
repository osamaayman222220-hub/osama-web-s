-- Rebuilt from the live catalog on 2027-01-02: the sandbox rebuild ate the
-- original commit and its text. This is the definition that is actually running,
-- read back with pg_get_functiondef / pg_get_triggerdef, not retyped.

CREATE OR REPLACE FUNCTION public.contact_messages_rate_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare cnt int;
begin
  if new.sender_phone is not null then
    select count(*) into cnt from public.contact_messages
     where sender_phone = new.sender_phone and created_at > now() - interval '1 hour';
    if cnt >= 3 then
      raise exception 'تم استلام 3 رسائل من نفس الرقم خلال ساعة. جرّب بعد شوية أو كلّمنا على واتساب.' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$function$
;

drop trigger if exists trg_contact_messages_rate_limit on public.contact_messages;
CREATE TRIGGER trg_contact_messages_rate_limit BEFORE INSERT ON public.contact_messages FOR EACH ROW EXECUTE FUNCTION contact_messages_rate_limit();
