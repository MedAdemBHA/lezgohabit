import { queryOptions } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";

/**
 * Standalone teams (Phase 5, migration 0087). A team is a private, pre-approved challenge with
 * one crew; its invite is the crew code (/c/<code>). The server validates everything.
 */
export const TEAM_LENGTHS = [7, 14, 21, 30, 40] as const;
export const TEAM_SIZE = { min: 2, max: 12, default: 6 } as const;
export const TEAM_MAX_HABITS = 6;
export const TEAM_NAME_MAX = 40;

export type TeamType = {
  key: "gym" | "study" | "reading" | "custom";
  name: Record<string, string>;
  blurb: Record<string, string>;
  habits: string[];
  color: string;
  sort: number;
};

export type CreatedTeam = {
  season_id: string;
  crew_id: string;
  code: string;
  days: number;
  ends_on: string;
};

type Rpc = (
  fn: string,
  params?: Record<string, unknown>,
) => Promise<{ data: unknown; error: Error | null }>;
const rpc = (...args: Parameters<Rpc>) => (supabase.rpc as unknown as Rpc)(...args);
const from = (table: string) =>
  (supabase.from as unknown as (t: string) => ReturnType<typeof supabase.from>)(table);

export const teamTypesQuery = queryOptions({
  queryKey: ["teamTypes"],
  staleTime: 30 * 60_000,
  queryFn: async () => {
    const { data, error } = await from("team_types").select("*").order("sort");
    if (error) throw error;
    return (data ?? []) as unknown as TeamType[];
  },
});

/** Adds or removes a habit key, keeping order and the 1–6 limit. */
export function toggleTeamHabit(current: string[], key: string) {
  if (current.includes(key)) return current.filter((k) => k !== key);
  if (current.length >= TEAM_MAX_HABITS) return current;
  return [...current, key];
}

export function teamInputError(input: {
  name: string;
  habits: string[];
  days: number;
  size: number;
}) {
  if (!input.name.trim() || input.name.trim().length > TEAM_NAME_MAX) return "name";
  if (input.habits.length < 1 || input.habits.length > TEAM_MAX_HABITS) return "habits";
  if (!(TEAM_LENGTHS as readonly number[]).includes(input.days)) return "days";
  if (input.size < TEAM_SIZE.min || input.size > TEAM_SIZE.max) return "size";
  return null;
}

export async function createTeam(input: {
  type: TeamType["key"];
  name: string;
  days: number;
  size: number;
  habits: string[];
}) {
  const { data, error } = await rpc("create_team", {
    _type: input.type,
    _name: input.name.trim(),
    _days: input.days,
    _max_members: input.size,
    _habits: input.habits.map((key) => ({ key })),
  });
  if (error) throw error;
  return data as CreatedTeam;
}

/** T7 team summary (team_summary, membership-checked on the server). Null when not a team. */
export type TeamSummary = {
  team_type: TeamType["key"];
  name: string;
  crew_id: string;
  starts_on: string;
  ends_on: string;
  ended: boolean;
  days_together: number;
  days_played: number;
  members: {
    user_id: string;
    name: string;
    avatar_url: string | null;
    role: string;
    consistency: number;
  }[];
  next_code: string | null;
  is_owner: boolean;
};

export const teamSummaryQuery = (uid: string, seasonId: string) =>
  queryOptions({
    queryKey: ["teamSummary", uid, seasonId],
    enabled: !!uid && !!seasonId,
    retry: false,
    queryFn: async () => {
      const { data, error } = await rpc("team_summary", { _season_id: seasonId });
      if (error) {
        // Before migration 0088 the function doesn't exist: behave as "not a team".
        if (/team_summary|function/i.test(error.message)) return null;
        throw error;
      }
      return (data ?? null) as TeamSummary | null;
    },
  });

/** T5: a personal habit only its owner sees; it counts for their own score, never the team's. */
export async function addPrivateHabit(key: string) {
  const { error } = await rpc("add_private_habit", { _key: key });
  if (error) throw error;
}
export async function removePrivateHabit(id: string) {
  const { error } = await rpc("remove_private_habit", { _id: id });
  if (error) throw error;
}

/** T8: start (or join) the next round of an ended team with the same habits. */
export async function teamGoAgain(seasonId: string) {
  const { data, error } = await rpc("team_go_again", { _season_id: seasonId });
  if (error) throw error;
  return data as { code: string; joined: boolean };
}
export async function teamJoinNext(seasonId: string) {
  const { error } = await rpc("team_join_next", { _season_id: seasonId });
  if (error) throw error;
}

/** A user_habits row is shared with the team unless explicitly private (shared = false). */
export function isPrivateHabit(habit: unknown) {
  return (habit as { shared?: boolean } | null)?.shared === false;
}
