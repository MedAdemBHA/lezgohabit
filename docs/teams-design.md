# Teams (Phase 5) — design note (T1)

Owner decisions (2026-11-29): build now (before 1 January); teams are **standalone**; the
**creator picks the size** (2–12); first types **Gym, Study, Reading, Custom**; lengths
7 / 14 / 21 / 30 / 40 days (plan default).

## What exists today

| Piece | Today | Reusable for teams? |
|---|---|---|
| Creator challenge (`create_creator_challenge`) | own season + `challenges` row + `challenge_habits` (1–6, targets), invite code | yes, but needs the creator role and has no crew |
| Crew (`crews`, `crew_members`) | membership, owner, `max_members` (2–50), leave, owner moderation (0073/0075) | yes |
| `join_crew(code)` | joins the crew's challenge (`join_challenge`) **and** the crew in one call | yes: the team invite link is `/c/<crew code>` |
| `crew_today` | per-member done/total today (Today crew status, P3.2) | yes: the team view on Today |
| Personal challenge | solo season; `join_challenge` refuses `audience='solo'` | no: extending it to several members means rewriting joins, feed, crews and scoring |
| Legacy `create_challenge(_audience='squad')` | crew + challenge, but no `challenge_habits` and an unapproved row that `join_crew` refuses | no |

## Options

- **(a) Reuse the creator-challenge machinery, without approval, unlisted and size-capped.**
  A team is a challenge row with `audience='creator'`, `approved=true`, `public_board=false`,
  `featured=false`, a new `team_type`, and one private crew (`kind='squad'`, `max_members` = the
  chosen size). Members get `season_entries.kind='creator'`, so Today, the crew status, nudges,
  the challenge feed (= the team), moderation and scoring work unchanged.
- **(b) Extend the personal challenge to several members.** Touches 9 server functions that
  branch on `kind='personal'` (joins, freeze, scoreboard, surrender, habit guards) and the
  client's private-challenge rules (P2.5).

**Recommendation: (a).** One new RPC (`create_team`) and two columns; every social feature
already exists for crews.

## Shape (T2–T4)

- `challenges.team_type` (`gym` | `study` | `reading` | `custom`, null for other challenges).
- `team_types` presets (readable by signed-in players): Gym = train, water, sleep 7 h;
  Study = focus blocks, no phone first hour, sleep before midnight; Reading = read 10 pages;
  Custom = empty. Editable within the existing 1–6 limit.
- `create_team(_type, _name, _days, _max_members, _habits)`: no approval; one active challenge per
  player (existing rule); 10 creations a day (same limit as challenges); faith templates are
  not offered as shared team habits (sensitive, see T5). Returns the crew code for `/c/<code>`.
- `user_habits.shared` (default true): T5 adds private personal extras (`shared=false`) that
  never reach team views.
- Excluded from the public catalogue (not featured/public) and from the creator dashboard.

## Status

| Task | Where |
|---|---|
| T1 design | this note |
| T2–T4 data model, presets, create in one screen | `0087_teams.sql`, `/team-new` |
| T5 private habits | `add_private_habit` / `remove_private_habit`; `crew_today`, `crew_activity`, `_best_habit_stat`, `wrapped_summary` filter `shared`; Small Wins skips private habits; invite preview shows habits + member count only (`0088`) |
| T6 team view on Today | crew status (P3.2) now counts shared habits only |
| T7 team summary | `team_summary`: days together (everyone finished every shared habit) + each member's consistency on shared habits; crew details |
| T8 round end | recap on Today (round over) and in history; `team_go_again` creates one next round, `team_join_next` for everyone else |
| T9 leaving | existing `leave_crew` hands ownership to the longest-standing member; results stay in history |
| T10 first screen | "Create a team" first on Today/Me without a challenge and on `/start` |
| T11 analytics | `team_created`, `team_member_joined`, `team_round_finished`, `team_restarted`; admin day-14 team health |

## Known limit

A player can have one active challenge. Someone in Winter Arc can't join a team until that
ends or they surrender it (existing rule, unchanged).
