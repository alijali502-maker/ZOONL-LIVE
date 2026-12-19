CREATE OR REPLACE FUNCTION public.pk_record_zoonl_live_gift_score()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
  v_battle_id integer;
BEGIN
  IF coalesce(NEW.coins_spent, 0) <= 0
     OR NEW.receiver_id IS NULL
     OR NEW.room_id IS NULL THEN
    RETURN NEW;
  END IF;

  -- Count gifts sent in either participating host's own live room.
  -- This keeps ordinary gift earnings untouched and only updates PK score.
  SELECT p.battle_id
    INTO v_battle_id
  FROM public.pk_participants p
  JOIN public.pk_battles b
    ON b.id = p.battle_id
  JOIN public.live_rooms r
    ON r.id = NEW.room_id
   AND r.owner_id = NEW.receiver_id
   AND r.is_live = true
  WHERE p.user_id = NEW.receiver_id
    AND b.battle_status = 'active'
    AND b.started_at IS NOT NULL
    AND NEW.created_at >= b.started_at
    AND (b.ended_at IS NULL OR NEW.created_at <= b.ended_at)
  ORDER BY b.started_at DESC NULLS LAST, b.id DESC
  LIMIT 1;

  IF v_battle_id IS NOT NULL THEN
    INSERT INTO public.pk_score_events
      (battle_id, user_id, gift_id, coins, score)
    VALUES
      (v_battle_id, NEW.receiver_id, NULL, NEW.coins_spent, NEW.coins_spent);

    UPDATE public.pk_participants
       SET score = coalesce(score, 0) + NEW.coins_spent
     WHERE battle_id = v_battle_id
       AND user_id = NEW.receiver_id;
  END IF;

  RETURN NEW;
END;
$function$;
