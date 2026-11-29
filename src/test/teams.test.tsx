import { readFileSync } from "node:fs";
import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import "@/lib/i18n";
import { teamInputError, toggleTeamHabit, TEAM_LENGTHS, TEAM_SIZE } from "@/lib/teams";

const sql = readFileSync("drizzle/migrations/0087_teams.sql", "utf8");

describe("teams: rules", () => {
  it("1–6 habits, toggled in order", () => {
    expect(toggleTeamHabit(["train"], "read")).toEqual(["train", "read"]);
    expect(toggleTeamHabit(["train", "read"], "train")).toEqual(["read"]);
    const six = ["a", "b", "c", "d", "e", "f"];
    expect(toggleTeamHabit(six, "g")).toBe(six);
  });
  it("validates name, habits, length and size like the server", () => {
    const ok = { name: "Gym crew", habits: ["train"], days: 21, size: 6 };
    expect(teamInputError(ok)).toBeNull();
    expect(teamInputError({ ...ok, name: " " })).toBe("name");
    expect(teamInputError({ ...ok, habits: [] })).toBe("habits");
    expect(teamInputError({ ...ok, days: 10 })).toBe("days");
    expect(teamInputError({ ...ok, size: 13 })).toBe("size");
    expect([...TEAM_LENGTHS]).toEqual([7, 14, 21, 30, 40]);
    expect(sql).toContain("_days NOT IN (7, 14, 21, 30, 40)");
    expect(sql).toContain(`_max_members NOT BETWEEN ${TEAM_SIZE.min} AND ${TEAM_SIZE.max}`);
  });
});

describe("teams: server safety (0087)", () => {
  it("no approval step, but unlisted: never in the public catalogue", () => {
    expect(sql).toMatch(
      /'creator', true, keys, false, false, false, today, ch_code, crid,\s*true, false/,
    );
    // approved = true, featured = false, public_board = false
  });
  it("one active challenge per player and a daily creation limit", () => {
    expect(sql).toContain("RAISE EXCEPTION 'active_challenge_exists'");
    expect(sql).toContain("RAISE EXCEPTION 'challenge_limit'");
  });
  it("faith habits are never shared team habits", () => {
    expect(sql).toContain("IF tpl.is_faith THEN RAISE EXCEPTION 'faith_not_allowed'");
  });
  it("guest accounts stay read-only and the creator owns the crew", () => {
    expect(sql).toContain("PERFORM public._guest_guard();");
    expect(sql).toContain("ON CONFLICT (crew_id, user_id) DO UPDATE SET role = 'owner'");
  });
  it("only signed-in players can create; teams stay out of the creator dashboard", () => {
    expect(sql).toContain(
      "REVOKE ALL ON FUNCTION public.create_team(text, text, integer, integer, jsonb) FROM PUBLIC, anon;",
    );
    expect(sql).toContain("c.team_type IS NULL");
  });
});

vi.mock("@tanstack/react-router", () => ({
  createFileRoute: () => (opts: object) => opts,
  Link: ({ children }: { children: React.ReactNode }) => <a>{children}</a>,
  useNavigate: () => vi.fn(),
}));
vi.mock("@/components/lezgo/page-title", () => ({
  PageTitle: ({ text }: { text: string }) => <h1>{text}</h1>,
}));
vi.mock("@/components/lezgo/app-shell", () => ({
  AppShell: ({ children }: { children: React.ReactNode }) => <div>{children}</div>,
}));
vi.mock("@/lib/data", async (orig) => ({
  ...(await orig<typeof import("@/lib/data")>()),
  useBase: () => ({ profile: { display_name: "Sami Ben", is_demo: false } }),
}));
vi.mock("@/integrations/supabase/client", () => {
  const types = [
    {
      key: "gym",
      name: { en: "Gym" },
      blurb: { en: "Train" },
      habits: ["train", "water", "sleep7"],
      color: "lime",
      sort: 1,
    },
  ];
  const templates = ["train", "water", "sleep7", "read"].map((key, i) => ({
    key,
    id: key,
    name: { en: key },
    icon: key,
    is_faith: false,
    default_target: 1,
    sort: i,
  }));
  return {
    supabase: {
      from: (table: string) => {
        const data = table === "team_types" ? types : templates;
        const q = { select: () => q, eq: () => q, order: async () => ({ data, error: null }) };
        return q;
      },
      rpc: vi.fn(),
    },
  };
});

describe("create-team screen", () => {
  it("picking a type pre-selects its preset habits and names the team", async () => {
    const { Route } = await import("@/routes/_authenticated/team-new");
    const Page = (Route as unknown as { component: () => React.JSX.Element }).component;
    render(
      <QueryClientProvider client={new QueryClient()}>
        <Page />
      </QueryClientProvider>,
    );
    fireEvent.click(await screen.findByRole("button", { name: /Gym/ }));
    await waitFor(() =>
      expect(screen.getByRole("button", { name: /train/ })).toHaveAttribute("aria-pressed", "true"),
    );
    expect(screen.getByRole("button", { name: /water/ })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByRole("button", { name: /^read$/ })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByDisplayValue("Sami's Gym team")).toBeInTheDocument();
  });
});
