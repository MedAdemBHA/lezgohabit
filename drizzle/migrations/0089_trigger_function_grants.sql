-- Security advisor follow-up: trigger functions from 0085/0088 were executable through the REST API
-- (harmless, Postgres refuses to run them outside a trigger, but they should not be exposed at all).
REVOKE ALL ON FUNCTION public.track_season_entry() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.track_checkin() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.track_crew_member() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.track_team_challenge() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.track_team_member() FROM PUBLIC, anon, authenticated;
