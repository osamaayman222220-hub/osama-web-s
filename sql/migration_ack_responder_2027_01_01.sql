-- ═══════════════════════════════════════════════════════════════════════════
--  رعاية — acknowledge_emergency بيرجّع مين شاف التنبيه الأول وإمتى
--
--  قبل كده كانت الدالة بترجّع {ok:true} وخلاص. لو أدمن تاني أكّد تنبيه اتأكد
--  قبله، الواجهة كانت هتقول له «أنت اللي شفته» — وده كذب صغير بيفسد سجل
--  الحادثة كلها وقت المراجعة. دلوقتي بترجّع:
--    acknowledged_at   وقت أول تأكيد
--    acknowledged_by   أول واحد أكّد
--    already           true لو كان متأكد قبلك
--    by_caller         true لو أنت أول واحد
--
--  التأكيد الأول بيفضل زي ما هو (coalesce)، فالنداء التاني مابيغيّرش حاجة.
-- ═══════════════════════════════════════════════════════════════════════════

create or replace function public.acknowledge_emergency(p_alert_id uuid)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_at timestamptz;
  v_by uuid;
  v_existed boolean;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'error', 'not_authenticated');
  end if;
  if not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'not_allowed');
  end if;

  select acknowledged_at into v_at from public.emergency_alerts where id = p_alert_id;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'alert_not_found');
  end if;
  v_existed := v_at is not null;

  update public.emergency_alerts
     set acknowledged_at = coalesce(acknowledged_at, now()),
         acknowledged_by = coalesce(acknowledged_by, v_uid)
   where id = p_alert_id
  returning acknowledged_at, acknowledged_by into v_at, v_by;

  return jsonb_build_object(
    'ok', true,
    'acknowledged_at', v_at,
    'acknowledged_by', v_by,
    'already', v_existed,
    'by_caller', v_by is not distinct from v_uid
  );
end;
$$;

revoke all on function public.acknowledge_emergency(uuid) from public, anon;
grant execute on function public.acknowledge_emergency(uuid) to authenticated;
