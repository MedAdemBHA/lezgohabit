import { readFileSync, readdirSync } from "node:fs";
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import "@/lib/i18n";
import { prefilledWins } from "@/lib/batch6-rules";
import { isPrivateHabit, type TeamSummary } from "@/lib/teams";
import type { Checkin, UserHabit } from "@/lib/data";

const sql = readFileSync("drizzle/migrations/0088_teams_sharing_rounds.sql", "utf8");

vi.mock("@tanstack/react-router", () => ({ useNavigate: () => vi.fn() }));
vi.mock("@/integrations/supabase/client", () => ({ supabase: { rpc: vi.fn() } }));

describe("T5 private habits never leave their owner", () => {
  it("every view others can see filters to shared habits", () => {
    for (const filter of [
      "uh.season_id = cr.season_id and uh.active and uh.shared", // crew_today (team view, T6)
      "ON uh.id = ci.user_habit_id AND uh.season_id = sid AND uh.shared", // crew_activity
      "(h.shared OR _viewer=_uid)", // profile card for others / share
      "h.season_id=_season_id AND h.shared AND", // Wrapped poster
    ])
      expect(sql).toContain(filter);
  });
  it("the public invite shows habits and a count, never member names", () => {
    const preview = sql.slice(
      sql.indexOf("FUNCTION public.crew_invite_preview"),
      sql.indexOf("T7 team summary"),
    );
    expect(preview).toContain("'members',(SELECT count(*)");
    expect(preview).not.toMatch(/display_name|handle/);
  });
  it("private habits are added only in a team, through a guarded RPC", () => {
    expect(sql).toMatch(/add_private_habit[\s\S]*_guest_guard\(\)[\s\S]*not_in_team/);
    expect(sql).toContain("NEW.shared IS FALSE THEN 6");
  });
  it("Small Wins never suggests a private habit", () => {
    const shared = { id: "a", shared: true, template: { key: "read" } } as unknown as UserHabit;
    const secret = { id: "b", shared: false, template: { key: "water" } } as unknown as UserHabit;
    const checks = [
      { user_habit_id: "a", value: 12 },
      { user_habit_id: "b", value: 3 },
    ] as Checkin[];
    expect(isPrivateHabit(secret)).toBe(true);
    expect(
      prefilledWins(
        [shared, secret].filter((h) => !isPrivateHabit(h)),
        checks,
      ),
    ).toEqual(["read"]);
    expect(readFileSync("src/routes/_authenticated/small-wins.tsx", "utf8")).toContain(
      "!isPrivateHabit(h)",
    );
  });
});

describe("T7–T9 rounds and membership", () => {
  it("team numbers use shared habits only and only members can read them", () => {
    expect(sql).toContain(
      "WHERE uh.user_id = _uid AND uh.season_id = _sid AND uh.active AND uh.shared",
    );
    expect(sql).toMatch(/team_summary[\s\S]*RAISE EXCEPTION 'forbidden'/);
  });
  it("go again creates one next round; later taps join it", () => {
    expect(sql).toContain("IF ch.next_challenge_id IS NOT NULL THEN");
    expect(sql).toContain("RAISE EXCEPTION 'round_not_finished'");
    expect(sql).toContain("FOR UPDATE");
  });
  it("owner leaving hands the team to the longest-standing member (existing leave_crew)", () => {
    const all = readdirSync("drizzle/migrations")
      .filter((f) => f.endsWith(".sql"))
      .map((f) => readFileSync(`drizzle/migrations/${f}`, "utf8"))
      .join("\n");
    expect(all).toMatch(
      /SELECT user_id INTO successor FROM public\.crew_members WHERE crew_id=_crew_id ORDER BY joined_at LIMIT 1/,
    );
  });
});

describe("T11 team analytics", () => {
  it("records the four team events and keeps the figure admin-only", () => {
    for (const e of ["team_created", "team_member_joined", "team_round_finished", "team_restarted"])
      expect(sql).toContain(`'${e}'`);
    expect(sql).toMatch(/admin_team_health[\s\S]*PERFORM public\._require_admin\(\);/);
  });
});

describe("team screens", () => {
  const summary: TeamSummary = {
    team_type: "gym",
    name: "Gym crew",
    crew_id: "c",
    starts_on: "2027-01-01",
    ends_on: "2027-01-21",
    ended: true,
    days_together: 9,
    days_played: 21,
    next_code: null,
    is_owner: true,
    members: [{ user_id: "u1", name: "Sami", avatar_url: null, role: "owner", consistency: 81 }],
  };
  it("the recap shows days together, consistency and one 'go again' action", async () => {
    const { TeamRecap } = await import("@/components/lezgo/team/team-recap");
    const { QueryClient, QueryClientProvider } = await import("@tanstack/react-query");
    render(
      <QueryClientProvider client={new QueryClient()}>
        <TeamRecap seasonId="s" summary={summary} />
      </QueryClientProvider>,
    );
    expect(screen.getByText("9/21 days together")).toBeInTheDocument();
    expect(screen.getByText("81%")).toBeInTheDocument();
    expect(screen.getAllByRole("button", { name: /Go again/ })).toHaveLength(1);
  });
  it("after someone started round 2, the action joins it instead", async () => {
    const { TeamRecap } = await import("@/components/lezgo/team/team-recap");
    const { QueryClient, QueryClientProvider } = await import("@tanstack/react-query");
    render(
      <QueryClientProvider client={new QueryClient()}>
        <TeamRecap seasonId="s" summary={{ ...summary, next_code: "ABC123" }} />
      </QueryClientProvider>,
    );
    expect(screen.getByRole("button", { name: /Join the next round/ })).toBeInTheDocument();
  });
});
