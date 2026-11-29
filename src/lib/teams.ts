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
