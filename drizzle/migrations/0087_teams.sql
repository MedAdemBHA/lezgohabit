-- Phase 5 (T2-T3): standalone teams built on the creator-challenge machinery (docs/teams-design.md).
-- A team = its own season + an unlisted, pre-approved challenge (audience 'creator', team_type set)
-- + one private crew whose code is the invite. Members are season_entries.kind='creator', so Today,
-- crew status, nudges, the feed, moderation and scoring work unchanged.

ALTER TABLE public.challenges ADD COLUMN IF NOT EXISTS team_type text;
ALTER TABLE public.challenges DROP CONSTRAINT IF EXISTS challenges_team_type_check;
ALTER TABLE public.challenges ADD CONSTRAINT challenges_team_type_check
  CHECK (team_type IS NULL OR team_type IN ('gym','study','reading','custom'));

-- T5 groundwork: personal extras (shared = false) never reach team views.
ALTER TABLE public.user_habits ADD COLUMN IF NOT EXISTS shared boolean NOT NULL DEFAULT true;

-- Team presets, editable by the creator within the 1-6 habit limit.
CREATE TABLE IF NOT EXISTS public.team_types (
  key text PRIMARY KEY CHECK (key IN ('gym','study','reading','custom')),
  name jsonb NOT NULL,
  blurb jsonb NOT NULL,
  habits text[] NOT NULL DEFAULT '{}',
  color text NOT NULL,
  sort integer NOT NULL
);
ALTER TABLE public.team_types ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS team_types_read ON public.team_types;
CREATE POLICY team_types_read ON public.team_types FOR SELECT TO authenticated USING (true);
GRANT SELECT ON public.team_types TO authenticated;
GRANT ALL ON public.team_types TO service_role;

INSERT INTO public.team_types(key, name, blurb, habits, color, sort) VALUES
 ('gym', '{"en":"Gym","fr":"Salle","ar":"النادي","aeb":"السبور"}',
  '{"en":"Train, drink water, sleep 7 hours.","fr":"Entraîne-toi, bois de l''eau, dors 7 heures.","ar":"تمرّن، اشرب الماء، ونم 7 ساعات.","aeb":"تمرّن، اشرب الماء، وارقد 7 سوايع."}',
  ARRAY['train','water','sleep7'], 'lime', 1),
 ('study', '{"en":"Study","fr":"Études","ar":"دراسة","aeb":"قراية"}',
  '{"en":"Focus blocks, no phone first hour, sleep before midnight.","fr":"Blocs de concentration, pas de téléphone la première heure, au lit avant minuit.","ar":"فترات تركيز، بلا هاتف في الساعة الأولى، ونوم قبل منتصف الليل.","aeb":"بلوكات تركيز، بلاش تليفون أول ساعة، وارقد قبل نص الليل."}',
  ARRAY['study_blocks','no_phone_first_hour','sleep_before_midnight'], 'blue', 2),
 ('reading', '{"en":"Reading","fr":"Lecture","ar":"قراءة","aeb":"مطالعة"}',
  '{"en":"Read 10 pages a day, together.","fr":"Lis 10 pages par jour, ensemble.","ar":"اقرأ 10 صفحات يوميًا، معًا.","aeb":"اقرا 10 صفحات كل نهار، مع بعضنا."}',
  ARRAY['read'], 'orange', 3),
 ('custom', '{"en":"Custom","fr":"Sur mesure","ar":"مخصّص","aeb":"على كيفك"}',
  '{"en":"Pick 1 to 6 habits for your team.","fr":"Choisis 1 à 6 habitudes pour ton équipe.","ar":"اختر من 1 إلى 6 عادات لفريقك.","aeb":"اختار من 1 لـ 6 عادات لفرقتك."}',
  '{}', 'purple', 4)
ON CONFLICT (key) DO UPDATE SET name = excluded.name, blurb = excluded.blurb, habits = excluded.habits,
  color = excluded.color, sort = excluded.sort;

-- T4: create a team in one call. No approval step; unlisted; size chosen by the creator.
CREATE OR REPLACE FUNCTION public.create_team(_type text, _name text, _days integer, _max_members integer, _habits jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE uid uuid := auth.uid(); today date; sid uuid; cid uuid; crid uuid; ch_code text; crew_code text;
  item jsonb; tpl public.habit_templates; pos integer := 0; keys text[]; tt public.team_types; demo boolean;
BEGIN
  PERFORM public._guest_guard();
  IF uid IS NULL THEN RAISE EXCEPTION 'not_authenticated'; END IF;
  SELECT * INTO tt FROM public.team_types WHERE key = _type;
  IF NOT FOUND OR char_length(trim(coalesce(_name, ''))) NOT BETWEEN 1 AND 40
     OR _days NOT IN (7, 14, 21, 30, 40) OR _max_members NOT BETWEEN 2 AND 12
     OR jsonb_typeof(_habits) <> 'array' OR jsonb_array_length(_habits) NOT BETWEEN 1 AND 6 THEN
    RAISE EXCEPTION 'invalid_team';
  END IF;
  IF (SELECT count(DISTINCT value->>'key') FROM jsonb_array_elements(_habits)) <> jsonb_array_length(_habits) THEN
    RAISE EXCEPTION 'duplicate_habit';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext(uid::text || 'challenge'));
  IF EXISTS (SELECT 1 FROM public.season_entries WHERE user_id = uid AND status = 'active') THEN
    RAISE EXCEPTION 'active_challenge_exists';
  END IF;
  IF (SELECT count(*) FROM public.challenges WHERE owner_id = uid AND created_at > now() - interval '1 day') >= 10 THEN
    RAISE EXCEPTION 'challenge_limit';
  END IF;
  today := public._local_today(uid);
  SELECT is_demo INTO demo FROM public.profiles WHERE id = uid;
  SELECT array_agg(value->>'key' ORDER BY ord) INTO keys FROM jsonb_array_elements(_habits) WITH ORDINALITY x(value, ord);

  -- Two distinct codes: one for the challenge row, one for the crew (the invite link).
  LOOP
    ch_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.challenges WHERE code = ch_code) AND NOT EXISTS (SELECT 1 FROM public.crews WHERE code = ch_code);
  END LOOP;
  LOOP
    crew_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
    EXIT WHEN crew_code <> ch_code AND NOT EXISTS (SELECT 1 FROM public.challenges WHERE code = crew_code) AND NOT EXISTS (SELECT 1 FROM public.crews WHERE code = crew_code);
  END LOOP;

  INSERT INTO public.seasons(slug, name, starts_on, ends_on, status, theme_color, challenge_owned, is_demo)
  VALUES ('team-' || lower(ch_code), jsonb_build_object('en', trim(_name), 'fr', trim(_name), 'ar', trim(_name), 'aeb', trim(_name)),
          today, today + _days - 1, 'live', tt.color, true, coalesce(demo, false))
  RETURNING id INTO sid;

  INSERT INTO public.crews(season_id, name, code, owner_id, kind, max_members, is_public, is_demo)
  VALUES (sid, trim(_name), crew_code, uid, 'squad', _max_members, false, coalesce(demo, false))
  RETURNING id INTO crid;

  INSERT INTO public.challenges(owner_id, season_id, name, template, days, audience, same_habits, habit_keys, faith_allowed,
    weekly_bosses, public_board, starts_on, code, crew_id, approved, featured, archived, is_demo, team_type)
  VALUES (uid, sid, trim(_name), 'custom', _days, 'creator', true, keys, false, false, false, today, ch_code, crid,
    true, false, false, coalesce(demo, false), _type)
  RETURNING id INTO cid;

  FOR item IN SELECT value FROM jsonb_array_elements(_habits) LOOP
    SELECT * INTO tpl FROM public.habit_templates WHERE key = item->>'key' AND NOT archived;
    IF NOT FOUND THEN RAISE EXCEPTION 'invalid_habit'; END IF;
    -- Faith habits stay personal and private (T5), never a shared team habit.
    IF tpl.is_faith THEN RAISE EXCEPTION 'faith_not_allowed'; END IF;
    IF coalesce((item->>'target')::numeric, tpl.default_target) <= 0
       OR coalesce((item->>'target')::numeric, tpl.default_target) > 1000000 THEN
      RAISE EXCEPTION 'invalid_target';
    END IF;
    INSERT INTO public.challenge_habits(season_id, template_id, habit_key, name, what_counts, kind, target, unit, rule, is_faith, position, is_demo)
    VALUES (sid, tpl.id, tpl.key, tpl.name, coalesce(nullif(tpl.what_counts, '{}'::jsonb), tpl.description), tpl.kind,
            coalesce((item->>'target')::numeric, tpl.default_target), tpl.unit, coalesce(tpl.default_rule, '{}'::jsonb),
            false, pos, coalesce(demo, false));
    pos := pos + 1;
  END LOOP;

  -- The creator joins through the same path as everyone else, then takes the crew's owner seat.
  -- join_challenge (crew mode) adds the creator to the team's crew as a member; promote to owner.
  -- The crew's max_members also caps the challenge itself (join_challenge 'challenge_full').
  PERFORM public.join_challenge(ch_code, 'crew');
  INSERT INTO public.crew_members(crew_id, user_id, role) VALUES (crid, uid, 'owner')
  ON CONFLICT (crew_id, user_id) DO UPDATE SET role = 'owner';

  RETURN jsonb_build_object('season_id', sid, 'challenge_id', cid, 'crew_id', crid, 'code', crew_code,
    'days', _days, 'ends_on', today + _days - 1);
END $$;
REVOKE ALL ON FUNCTION public.create_team(text, text, integer, integer, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_team(text, text, integer, integer, jsonb) TO authenticated;

-- Teams are not creator challenges: keep them out of the creator dashboard.
DO $$
DECLARE f text; fixed text;
BEGIN
  SELECT pg_get_functiondef('public.creator_dashboard()'::regprocedure) INTO f;
  IF position('team_type IS NULL' IN f) > 0 THEN RETURN; END IF;
  fixed := replace(f, 'c.audience=''creator''', 'c.audience=''creator'' AND c.team_type IS NULL');
  IF fixed = f THEN RAISE EXCEPTION 'creator_dashboard filter not found'; END IF;
  EXECUTE fixed;
END $$;
