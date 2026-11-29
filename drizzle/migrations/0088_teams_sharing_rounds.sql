-- Phase 5 (T5-T9, T11) on top of 0087_teams.sql. Requires 0085 (product_events) and 0087.
--   T5 private personal habits in a team (user_habits.shared = false) that never reach team views,
--      the crew activity feed, other people's profile cards or Wrapped stats.
--   T6 team view on Today counts shared habits only (crew_today).
--   T7 team_summary: days together and each member's consistency on shared habits.
--   T8 round end: team_go_again / team_join_next start the next round with the same habits.
--   T9 leave_crew already hands ownership to the longest-standing member and keeps results.
--   T11 team events and the day-14 team health figure.

-- ---------------------------------------------------------------- T5 private habits
-- A private habit is allowed beyond the team's shared list (still at most 6 active habits).
DO $$
DECLARE f text; fixed text;
BEGIN
  SELECT pg_get_functiondef('public.validate_user_habit()'::regprocedure) INTO f;
  IF position('NEW.shared IS FALSE' IN f) = 0 THEN
    fixed := replace(f, 'lim:=CASE WHEN listed>0 THEN least(6,listed)', 'lim:=CASE WHEN NEW.shared IS FALSE THEN 6 WHEN listed>0 THEN least(6,listed)');
    IF fixed = f THEN RAISE EXCEPTION 'validate_user_habit limit not found'; END IF;
    EXECUTE fixed;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public._team_season(_uid uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT e.season_id FROM public.season_entries e JOIN public.challenges c ON c.season_id = e.season_id
  WHERE e.user_id = _uid AND e.status = 'active' AND c.team_type IS NOT NULL LIMIT 1
$$;
REVOKE ALL ON FUNCTION public._team_season(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.add_private_habit(_key text, _target numeric DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uid uuid := auth.uid(); sid uuid; tpl public.habit_templates; hid uuid; pos integer;
BEGIN
  PERFORM public._guest_guard();
  IF uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  sid := public._team_season(uid);
  IF sid IS NULL THEN RAISE EXCEPTION 'not_in_team'; END IF;
  SELECT * INTO tpl FROM public.habit_templates WHERE key = _key AND NOT archived AND key <> 'custom';
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid_habit'; END IF;
  IF coalesce(_target, tpl.default_target) <= 0 OR coalesce(_target, tpl.default_target) > 1000000 THEN RAISE EXCEPTION 'invalid_target'; END IF;
  IF EXISTS (SELECT 1 FROM public.user_habits WHERE user_id = uid AND season_id = sid AND template_id = tpl.id AND active) THEN
    RAISE EXCEPTION 'duplicate_habit';
  END IF;
  SELECT coalesce(max(position), -1) + 1 INTO pos FROM public.user_habits WHERE user_id = uid AND season_id = sid;
  PERFORM set_config('lezgo.habit_rpc', 'on', true);
  INSERT INTO public.user_habits(user_id, season_id, template_id, kind, target, unit, position, what_counts, rule, shared)
  VALUES (uid, sid, tpl.id, tpl.kind, coalesce(_target, tpl.default_target), tpl.unit, pos,
          coalesce(nullif(tpl.what_counts, '{}'::jsonb), tpl.description), coalesce(tpl.default_rule, '{}'::jsonb), false)
  RETURNING id INTO hid;
  PERFORM set_config('lezgo.habit_rpc', 'off', true);
  PERFORM public.recompute_day(uid, sid, public._local_today(uid));
  RETURN hid;
END $$;

CREATE OR REPLACE FUNCTION public.remove_private_habit(_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uid uuid := auth.uid(); h public.user_habits;
BEGIN
  PERFORM public._guest_guard();
  IF uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  SELECT * INTO h FROM public.user_habits WHERE id = _id AND user_id = uid AND NOT shared AND active;
  IF NOT FOUND THEN RAISE EXCEPTION 'habit_not_found'; END IF;
  PERFORM set_config('lezgo.habit_rpc', 'on', true);
  UPDATE public.user_habits SET active = false WHERE id = _id;
  PERFORM set_config('lezgo.habit_rpc', 'off', true);
  PERFORM public.recompute_day(uid, h.season_id, public._local_today(uid));
END $$;
REVOKE ALL ON FUNCTION public.add_private_habit(text, numeric) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.remove_private_habit(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_private_habit(text, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.remove_private_habit(uuid) TO authenticated;

-- Private habits never leave their owner: patch every view that shows a member's habits to others.
DO $$
DECLARE f text; fixed text; r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    -- T6: team view on Today / crew details (done, total, missing names).
    ('public.crew_today(uuid)', 'uh.season_id = cr.season_id and uh.active', 'uh.season_id = cr.season_id and uh.active and uh.shared'),
    -- Crew activity feed of check-ins.
    ('public.crew_activity(uuid)', 'ON uh.id = ci.user_habit_id AND uh.season_id = sid', 'ON uh.id = ci.user_habit_id AND uh.season_id = sid AND uh.shared'),
    -- Profile card stat seen by others or shared outside the app.
    ('public._best_habit_stat(uuid,uuid,uuid)', 'WHERE h.user_id=_uid AND h.season_id=_sid AND (', 'WHERE h.user_id=_uid AND h.season_id=_sid AND (h.shared OR _viewer=_uid) AND ('),
    -- Wrapped poster stats (exported image).
    ('public.wrapped_summary(uuid)', 'WHERE h.user_id=uid AND h.season_id=_season_id AND (NOT ht.is_faith OR', 'WHERE h.user_id=uid AND h.season_id=_season_id AND h.shared AND (NOT ht.is_faith OR')
  ) v(sig, old_text, new_text) LOOP
    SELECT pg_get_functiondef(r.sig::regprocedure) INTO f;
    IF position(r.new_text IN f) > 0 THEN CONTINUE; END IF;
    fixed := replace(f, r.old_text, r.new_text);
    IF fixed = f THEN RAISE EXCEPTION '% filter point not found', r.sig; END IF;
    EXECUTE fixed;
  END LOOP;
END $$;

-- Invite preview (public, narrow): team habits and member count, never member names.
CREATE OR REPLACE FUNCTION public.crew_invite_preview(_code text)
 RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $function$
  SELECT jsonb_build_object('name',c.name,'event',s.name,'starts_on',s.starts_on,'ends_on',s.ends_on,
    'full',(SELECT count(*) FROM public.crew_members m WHERE m.crew_id=c.id)>=c.max_members,
    'ended',s.frozen_at IS NOT NULL OR s.status='ended' OR s.ends_on<public._event_today(),
    'members',(SELECT count(*) FROM public.crew_members m WHERE m.crew_id=c.id),
    'max_members',c.max_members,
    'team_type',(SELECT ch.team_type FROM public.challenges ch WHERE ch.season_id=s.id LIMIT 1),
    'habits',(SELECT coalesce(jsonb_agg(jsonb_build_object('key',h.habit_key,'name',h.name,'target',h.target,'unit',h.unit) ORDER BY h.position),'[]'::jsonb)
              FROM public.challenge_habits h WHERE h.season_id=s.id))
  FROM public.crews c JOIN public.seasons s ON s.id=c.season_id
  WHERE c.code=upper(trim(_code)) AND c.kind<>'duo' AND NOT c.archived AND NOT c.is_demo
    AND NOT s.archived AND s.published AND NOT s.is_demo
    AND (NOT s.challenge_owned OR EXISTS(SELECT 1 FROM public.challenges ch WHERE ch.season_id=s.id
      AND ch.audience<>'solo' AND ch.approved AND NOT ch.archived))
$function$;

-- ---------------------------------------------------------------- T7 team summary
-- Shared-habit completion of one member on one day (0..1); private habits never count here.
CREATE OR REPLACE FUNCTION public._shared_completion(_uid uuid, _sid uuid, _day date) RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
  SELECT coalesce(avg(public._habit_completion(uh.kind, uh.target, ci.value, ci.detail)), 0)
  FROM public.user_habits uh
  LEFT JOIN public.checkins ci ON ci.user_habit_id = uh.id AND ci.day = _day
  WHERE uh.user_id = _uid AND uh.season_id = _sid AND uh.active AND uh.shared
$$;
REVOKE ALL ON FUNCTION public._shared_completion(uuid, uuid, date) FROM PUBLIC, anon, authenticated;

ALTER TABLE public.challenges ADD COLUMN IF NOT EXISTS next_challenge_id uuid REFERENCES public.challenges(id) ON DELETE SET NULL;

-- Not STABLE: reading an ended round records team_round_finished (once per season).
CREATE OR REPLACE FUNCTION public.team_summary(_season_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uid uuid := auth.uid(); ch public.challenges; s public.seasons; last_day date; together integer := 0; d date;
  members jsonb; next_code text; ended boolean;
BEGIN
  IF uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  SELECT * INTO ch FROM public.challenges WHERE season_id = _season_id AND team_type IS NOT NULL;
  IF NOT FOUND THEN RETURN NULL; END IF;
  -- Members and past members (their result is kept) may read it; nobody else.
  IF NOT EXISTS (SELECT 1 FROM public.season_entries WHERE season_id = _season_id AND user_id = uid) THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  SELECT * INTO s FROM public.seasons WHERE id = _season_id;
  ended := s.ends_on < public._local_today(uid);
  last_day := least(s.ends_on, public._local_today(uid) - 1);
  -- A day counts "together" when every current member completed every shared habit.
  d := s.starts_on;
  WHILE d <= last_day LOOP
    IF EXISTS (SELECT 1 FROM public.crew_members m WHERE m.crew_id = ch.crew_id)
       AND NOT EXISTS (SELECT 1 FROM public.crew_members m WHERE m.crew_id = ch.crew_id
                       AND public._shared_completion(m.user_id, _season_id, d) < 1) THEN
      together := together + 1;
    END IF;
    d := d + 1;
  END LOOP;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'user_id', p.id, 'name', p.display_name, 'avatar_url', p.avatar_url, 'role', m.role,
      'consistency', CASE WHEN last_day < greatest(s.starts_on, (e.joined_at AT TIME ZONE coalesce(p.timezone, 'Africa/Tunis'))::date) THEN 0
        ELSE round(100.0 * (SELECT count(*) FROM generate_series(greatest(s.starts_on, (e.joined_at AT TIME ZONE coalesce(p.timezone, 'Africa/Tunis'))::date), last_day, interval '1 day') g(day)
                            WHERE public._shared_completion(p.id, _season_id, g.day::date) >= 0.6)
             / (last_day - greatest(s.starts_on, (e.joined_at AT TIME ZONE coalesce(p.timezone, 'Africa/Tunis'))::date) + 1)) END
    ) ORDER BY m.joined_at), '[]'::jsonb) INTO members
  FROM public.crew_members m JOIN public.profiles p ON p.id = m.user_id
  JOIN public.season_entries e ON e.user_id = m.user_id AND e.season_id = _season_id
  WHERE m.crew_id = ch.crew_id;
  SELECT cr.code INTO next_code FROM public.challenges nx JOIN public.crews cr ON cr.id = nx.crew_id WHERE nx.id = ch.next_challenge_id;
  IF ended THEN PERFORM public._track('team_round_finished', ch.owner_id, _season_id); END IF;
  RETURN jsonb_build_object('team_type', ch.team_type, 'name', ch.name, 'crew_id', ch.crew_id,
    'starts_on', s.starts_on, 'ends_on', s.ends_on, 'ended', ended, 'days_together', together,
    'days_played', greatest(0, last_day - s.starts_on + 1), 'members', members, 'next_code', next_code,
    'is_owner', ch.owner_id = uid);
END $$;
REVOKE ALL ON FUNCTION public.team_summary(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.team_summary(uuid) TO authenticated;

-- ---------------------------------------------------------------- T8 next round
-- An ended round no longer blocks a new one for this player.
CREATE OR REPLACE FUNCTION public._close_ended_team_entry(_uid uuid, _sid uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  UPDATE public.season_entries e SET status = 'completed', ended_at = coalesce(e.ended_at, now()), end_reason = coalesce(e.end_reason, 'completed')
  FROM public.seasons s WHERE s.id = e.season_id AND e.user_id = _uid AND e.season_id = _sid
    AND e.status = 'active' AND s.ends_on < public._local_today(_uid);
END $$;
REVOKE ALL ON FUNCTION public._close_ended_team_entry(uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.team_go_again(_season_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uid uuid := auth.uid(); ch public.challenges; s public.seasons; size integer; res jsonb; next_code text; habits jsonb;
BEGIN
  PERFORM public._guest_guard();
  IF uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  SELECT * INTO ch FROM public.challenges WHERE season_id = _season_id AND team_type IS NOT NULL FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM public.season_entries WHERE season_id = _season_id AND user_id = uid) THEN
    RAISE EXCEPTION 'forbidden';
  END IF;
  SELECT * INTO s FROM public.seasons WHERE id = _season_id;
  IF s.ends_on >= public._local_today(uid) THEN RAISE EXCEPTION 'round_not_finished'; END IF;
  -- Someone already started the next round: join it instead of creating a second one.
  IF ch.next_challenge_id IS NOT NULL THEN
    SELECT cr.code INTO next_code FROM public.challenges nx JOIN public.crews cr ON cr.id = nx.crew_id WHERE nx.id = ch.next_challenge_id;
    PERFORM public.team_join_next(_season_id);
    RETURN jsonb_build_object('code', next_code, 'joined', true);
  END IF;
  PERFORM public._close_ended_team_entry(uid, _season_id);
  SELECT max_members INTO size FROM public.crews WHERE id = ch.crew_id;
  SELECT jsonb_agg(jsonb_build_object('key', habit_key, 'target', target) ORDER BY position) INTO habits
  FROM public.challenge_habits WHERE season_id = _season_id;
  res := public.create_team(ch.team_type, ch.name, ch.days, size, habits);
  UPDATE public.challenges SET next_challenge_id = (res->>'challenge_id')::uuid WHERE id = ch.id;
  PERFORM public._track('team_restarted', uid, (res->>'season_id')::uuid, jsonb_build_object('previous', _season_id));
  RETURN res || jsonb_build_object('joined', false);
END $$;

CREATE OR REPLACE FUNCTION public.team_join_next(_season_id uuid) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uid uuid := auth.uid(); code text;
BEGIN
  PERFORM public._guest_guard();
  IF uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.season_entries WHERE season_id = _season_id AND user_id = uid) THEN RAISE EXCEPTION 'forbidden'; END IF;
  SELECT cr.code INTO code FROM public.challenges ch JOIN public.challenges nx ON nx.id = ch.next_challenge_id
    JOIN public.crews cr ON cr.id = nx.crew_id WHERE ch.season_id = _season_id;
  IF code IS NULL THEN RAISE EXCEPTION 'no_next_round'; END IF;
  PERFORM public._close_ended_team_entry(uid, _season_id);
  RETURN public.join_crew(code);
END $$;
REVOKE ALL ON FUNCTION public.team_go_again(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.team_join_next(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.team_go_again(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.team_join_next(uuid) TO authenticated;

-- ---------------------------------------------------------------- T11 team analytics
ALTER TABLE public.product_events DROP CONSTRAINT IF EXISTS product_events_event_check;
ALTER TABLE public.product_events ADD CONSTRAINT product_events_event_check CHECK (event IN (
  'visit_start','challenge_joined','first_log','day7_log','crew_size_changed',
  'team_created','team_member_joined','team_round_finished','team_restarted'));
CREATE UNIQUE INDEX IF NOT EXISTS product_events_team_once
  ON public.product_events(event, season_id) WHERE event IN ('team_created','team_round_finished');

CREATE OR REPLACE FUNCTION public.track_team_challenge() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF NEW.team_type IS NOT NULL AND NOT NEW.is_demo THEN
    PERFORM public._track('team_created', NEW.owner_id, NEW.season_id, jsonb_build_object('type', NEW.team_type));
  END IF;
  RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS track_team_challenge ON public.challenges;
CREATE TRIGGER track_team_challenge AFTER INSERT ON public.challenges FOR EACH ROW EXECUTE FUNCTION public.track_team_challenge();

CREATE OR REPLACE FUNCTION public.track_team_member() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE sid uuid;
BEGIN
  SELECT ch.season_id INTO sid FROM public.challenges ch WHERE ch.crew_id = NEW.crew_id AND ch.team_type IS NOT NULL;
  IF sid IS NOT NULL AND NOT NEW.is_demo THEN PERFORM public._track('team_member_joined', NEW.user_id, sid); END IF;
  RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS track_team_member ON public.crew_members;
CREATE TRIGGER track_team_member AFTER INSERT ON public.crew_members FOR EACH ROW EXECUTE FUNCTION public.track_team_member();

-- Share of teams that still have at least three members logging a shared habit on day 14.
CREATE OR REPLACE FUNCTION public.admin_team_health() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE eligible integer; healthy integer;
BEGIN
  PERFORM public._require_admin();
  WITH teams AS (
    SELECT ch.season_id, s.starts_on + 13 AS day14 FROM public.challenges ch JOIN public.seasons s ON s.id = ch.season_id
    WHERE ch.team_type IS NOT NULL AND NOT ch.is_demo AND ch.days >= 14 AND s.starts_on + 13 < (now() AT TIME ZONE 'Africa/Tunis')::date
  ), active AS (
    SELECT t.season_id, count(DISTINCT ci.user_id) AS loggers FROM teams t
    JOIN public.user_habits uh ON uh.season_id = t.season_id AND uh.shared
    JOIN public.checkins ci ON ci.user_habit_id = uh.id AND ci.day = t.day14 AND ci.value > 0
    GROUP BY t.season_id
  )
  SELECT (SELECT count(*) FROM teams), (SELECT count(*) FROM active WHERE loggers >= 3) INTO eligible, healthy;
  RETURN jsonb_build_object('eligible', eligible, 'healthy', healthy,
    'share', CASE WHEN eligible > 0 THEN round(100.0 * healthy / eligible) ELSE 0 END,
    'teams', (SELECT count(*) FROM public.challenges WHERE team_type IS NOT NULL AND NOT is_demo));
END $$;
REVOKE ALL ON FUNCTION public.admin_team_health() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_team_health() TO authenticated;
