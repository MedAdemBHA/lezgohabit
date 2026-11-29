-- One name per habit (P1.3) also on challenge cards: challenge_habits kept the name copied when
-- the challenge was set up ("Dormir 7 h") while Today shows the library name ("Dormir 7 heures").
-- Names only; targets, rules and kinds are untouched, so locked challenges stay locked.
UPDATE public.challenge_habits ch SET name = t.name
FROM public.habit_templates t
WHERE ch.template_id = t.id AND ch.name IS DISTINCT FROM t.name;
