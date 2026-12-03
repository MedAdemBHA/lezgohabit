# Lezgo Product Map

27 November 2026 · `main` at `b97b22d`

Lezgo’s core loop is **pick a challenge → check in on Today → see progress → come back tomorrow**. A private challenge gives players a place to follow their own routine. Official and creator challenges add shared habits, a challenge feed and board, and optional crews. Most other features support one of those two experiences.

Use the [role map](#roles-and-access) to pick a perspective, the [screen inventory](#screen-inventory) to find the exact screen, and the [review priorities](#review-priorities) to decide what to work on next.

## Roles and access

A role, a challenge type and a player state can overlap. For example, an approved creator can play an official challenge as a regular member, and a solo player in Winter Arc is still in a shared challenge with a Feed and Board.

| Person or state | What they see | What they can do and where access stops |
| --- | --- | --- |
| **Signed-out visitor** | Home, catalogue, public event rules and dates, invite preview, legal pages, sign-in and a five-step interactive tour. | Browse, choose a challenge or play mode, enter a crew or creator code, build a private challenge draft and continue to sign-in. Saving an entry or reminder requires an account. Preview data is limited to public event or invite information. |
| **Guest in sample mode** | Sample Today, Feed, Board and Me, with a guest banner and sign-up prompt. Appears as an entry option when the deployment has a seeded, configured guest account. | Explore sample screens and local UI. Checking in, joining, posting, reacting, saving account changes and other app writes are read-only. A blocked write can open a sign-up sheet. A real account starts with its own data. |
| **Signed in, profile incomplete** | Finish your profile, with name, handle, country and an 18+ confirmation. | Save a valid available handle and complete setup. The app then resumes the saved join or protected destination. Admin entry has its own server authorization path. |
| **Player without an active challenge** | Today with a pick-next action and history, Board with a pick-next state, Feed with a pick-next or previous completion state, and Me with history, settings and other routes. | Browse, start or join an eligible challenge, change preferences, review personal history and open eligible past recaps. New daily scoring needs an active, playable challenge. |
| **Private personal player** | Their own habit list, score and progress. Board has personal points and consistency. | Play solo and log the selected habits. The personal challenge has no shared membership or peer board. Review the social controls that currently appear around this state in the common shell. |
| **Shared challenge player, solo mode** | Today plus challenge Feed and Board, history, Me and the available extras. Crew has a create or join state. | Follow the event’s prescribed habits, check in, participate in the allowed feed and join or create a crew where eligible. Country Board applies to official challenges once the player-count threshold is met. |
| **Crew member** | Shared challenge UI plus crew Feed, today activity, member progress, sync, invite code and a Crew Board scope. | Nudge eligible crew members, give respect, post or react within the allowed audience, share the invite, report a member or post, and leave the crew. Crew membership governs crew data. |
| **Crew owner** | Member screens plus a **Manage community** entry in Crew details. | Review reports and restrictions, hide or restore scoped posts, mute or unmute, ban or unban, remove a crew member, transfer ownership, or rotate the invite code. Actions are scoped to the owned crew and logged. |
| **Buddy candidate or paired player** | Find a Buddy from Me. A player with a missing or ineligible birth date sees the age gate. Eligible players see Browse and Invites, or their current buddy and duo progress. | Save an adult date of birth, filter matches by language, timezone, goals or gender, invite, accept, decline, remove, block and report. Pairing requires mutual consent and is limited to one buddy. Duo and crew sync share one scoring bonus. |
| **Creator applicant** | Creator request screen under Me → Create challenge. Pending applicants see their request state. | Request access. Admin approval grants the protected creator role. |
| **Approved creator** | Creator dashboard in Me, a challenge builder and stats for owned challenges. An eligible owned creator challenge exposes moderation. | Set the challenge name, dates, duration, shared habits, targets or applicable rules, and cover color. Share a six-character code or invite link, review participant/check-in/surrender totals, and moderate the eligible owned challenge, including posting an announcement. Public catalogue placement depends on approval and featuring. |
| **Muted, banned, removed or reported player** | Affected players can find scoped moderation notices in Settings. History can show removal from a challenge. | A mute restricts posting in its scope. Crew removal or a crew ban can end that membership. A challenge ban can end the entry and preserve a snapshot. An affected player can request review for an eligible notice. Reinstatement depends on challenge and enrollment state. |
| **Platform admin** | A separate 12-section dashboard, plus the creator builder and creator dashboard where available. | Manage official events, platform safety, users, roles, creators, crews and challenges, habit templates, scoring exceptions, announcements, flags and demo data. Admin authorization and sensitive writes are checked server-side and audited. |

[Route guard](../src/routes/_authenticated/route.tsx) · [Guest UI](../src/components/lezgo/guest.tsx) · [Guest write rules](../drizzle/migrations/0058_guest_read_only.sql) · [Challenge and crew rules](../drizzle/migrations/0064_creators_and_crews.sql) · [Scoped permissions](../drizzle/migrations/0073_scoped_moderation.sql) · [Moderation outcomes](../drizzle/migrations/0075_moderation_fixes.sql) · [Admin creator access](../drizzle/migrations/0079_admins_can_create_challenges.sql)

## Main flows

```mermaid
flowchart LR
    Discover[Home or invite] --> Choose[Pick a challenge]
    Choose --> Personal[Private habit plan]
    Choose --> Shared[Shared habits and play mode]
    Personal --> Entry[Sign in and finish profile if needed]
    Shared --> Entry
    Entry --> Today[Today and daily check-in]
    Today --> Progress[Score and progress]
    Today --> Community[Feed and Crew for shared play]
    Progress --> Return[Return tomorrow]
    Return --> Today
    Progress --> Results[Challenge History and eligible recap]
```

### Joining and starting a challenge

| Entry | Steps | Important branches |
| --- | --- | --- |
| **Join an official challenge** | Home → Browse challenges → choose an open event → Solo, Find me a crew, Create a crew, or Join with a code → sign-in if needed → profile setup if needed → Today. An existing account confirms a join summary in the catalogue. | One active entry at a time. Already enrolled goes to Today. Closed, upcoming, full and invalid invitations get separate messages. An event join can succeed even when the subsequent crew step fails. The recovery path keeps the challenge and offers a return to Today. |
| **Create a private personal challenge** | Catalogue → Start a private challenge → select a duration and 1–6 habits → sign in or confirm → Today. | Choices are 7, 14, 21, 30, 40, 66 and 90 days. The builder uses template defaults, excludes faith and custom templates, and automatically names the challenge. |
| **Use a crew or creator invitation** | Open a shared `/c/<code>` URL or enter the six-character code on Home or in the catalogue → preview → join with an eligible account → Today. | Creator invites can lead to the play-mode step in the catalogue. An onboarded account can join directly from the invite page. A crew code resolves to that crew and its event. An ended creator challenge can offer an eligible player their recap. |
| **Set an upcoming reminder** | Catalogue → tap an upcoming challenge → view dates and habit rules → turn the reminder on or off. A signed-out player can sign in and return to the event detail. | A reminder does not reserve a spot. The catalogue uses the event ID. The Seasons screen has an additional reminder entry. |
| **Open a protected link** | Protected URL → sign-in with the destination carried forward → finish profile if required → original screen. | Player sign-in uses Google by default. Public magic links require a build setting. Admin sign-in also offers email magic links for existing accounts. A standalone app tour is available on player sign-in. |

Find me a crew reuses the player’s current crew, joins a suitable open six-person crew, or creates a public six-person squad when no suitable crew is available. Create a crew during joining makes a named six-person squad. Crew’s own create sheet exposes more controls for name, type and size. [Catalogue](../src/routes/start.tsx) · [Join completion](../src/lib/start-flow.ts) · [Invite page](../src/routes/c.$code.tsx) · [Sign-in](../src/routes/auth.tsx) · [Profile setup](../src/routes/_authenticated/onboarding.tsx) · [Crew matching](../drizzle/migrations/0064_creators_and_crews.sql)

### Playing, returning and finishing

1. **Today opens the current challenge.** The header shows the challenge name and day. The score card and habit tiles show daily progress and server-awarded points. Each habit opens the input its rule requires.
2. **Check in.** A binary habit takes one tap. A measured habit opens a sheet with a full-target shortcut and partial entry where supported. Timers, quit habits, Detox and Salat each have their own handling. The UI mirrors completion during the save. Postgres determines the score.
3. **Return and build a streak.** The first played day offers a welcome card. Playing day two can introduce streaks and the solo Ghost comparison. Day three introduces the optional bonus area, dare, proof and Small Wins entry. A configured Boss can be introduced on day five. A perfect day can surface the Time Capsule earlier. Late joiners progress through these introductions based on their participation day.
4. **Check progress or share.** Board answers how the player is doing against a shared group or against their own private goal. Feed and Crew provide the social loop. Me holds badges, the Trail, Settings and deeper features.
5. **Close the day or let the cutoff pass.** Close My Day records a private mood and optional intention for tomorrow and finalizes the day. The server also closes eligible days at the local 03:00 boundary. Under the cutoff rules, a late-night app session may still be working on yesterday’s score.
6. **Finish or leave.** Challenge History retains active, completed and surrendered entries. Leaving uses a confirmation and produces a saved recap, then offers another challenge. A completed result can unlock Wrapped after finalization. A trophy requires enough qualifying days over the full challenge. The plan shows when a late joiner can still reach it.

The displayed challenge plan counts a good day at 60% completion and targets the ceiling of 75% of challenge days for a trophy. Scores, badges, trophies, streaks, shields, comeback and freeze results are based on saved server data. Boss season bonuses are tracked separately from the daily cap. [Today](../src/routes/_authenticated/today.tsx) · [Challenge plan](../src/lib/challenge-plan.ts) · [Close My Day](../src/routes/_authenticated/lights-out.tsx) · [Day finalization](../drizzle/migrations/0050_score_integrity_day_lock.sql) · [Season results](../drizzle/migrations/0057_score_integrity_season_snapshot.sql)

### Community, pairing and hosting

| Flow | What happens |
| --- | --- |
| **Post and respond** | Feed → New post → proof, thought or win → choose an available audience → publish. Crew Feed starts the composer in the crew audience. Eligible readers can react, hide or report a post. A player can remove their own post. One reaction per person per post is enforced. A permitted admin or creator can pin eligible challenge posts. |
| **Support a crew** | Today’s crew strip or Feed → Crew → member activity, sync and feed. Nudge an eligible member, respect an activity or moment, invite another person, or open Crew details for the roster and leave action. |
| **Find a buddy** | Me → Find a Buddy → verify birthday if needed → browse matches or open Invites → send or respond to a request → mutual acceptance creates a duo. Profile and Buddy screens can display the pairing. Pairing, blocking and reporting use separate server actions. |
| **Create a challenge for others** | Me → Create challenge → apply or enter the builder if authorized → name, start and duration → pick 1–6 habits and set supported targets/rules → confirm and get code or share link. The dashboard tracks the creator’s own challenges. Admin runs official events from a different workflow. |
| **Moderate and appeal** | Player reports a post or member → crew owner, eligible creator or platform admin opens the scoped queue → resolves or places a restriction with a reason → affected player sees a notice → eligible appeal goes to platform admin. The admin records a response. Reversing the restriction is a separate moderation action. A reversal can attempt reinstatement where eligible. |

[Composer](../src/components/lezgo/community/compose.tsx) · [Post controls](../src/components/lezgo/community/post-card.tsx) · [Crew](../src/routes/_authenticated/crew.tsx) · [Buddy flow](../src/routes/_authenticated/buddies.tsx) · [Creator builder](../src/routes/_authenticated/create-challenge.tsx) · [Moderation panel](../src/components/lezgo/community/moderation.tsx) · [Notices and appeals](../src/components/lezgo/community/moderation-notices.tsx)

## Screen inventory

The signed-in shell has four primary tabs in English — **Today**, **Feed**, **Board** and **Me**. Feed contains a **Challenge** and **My crew** switch. Within Me, the top controls open sharing and Settings, and the More section links to additional player tools. The app supports English, French, Arabic and Tunisian Arabic, including RTL layouts. Desktop centers the player shell at mobile width. Public entry and Admin have their own layouts. [Tabs](../src/components/lezgo/app-shell.tsx) · [English labels](../src/lib/i18n/en.ts) · [Languages](../src/lib/i18n/index.ts)

### Entry and primary screens

| Screen | Interface and main action | Main conditions |
| --- | --- | --- |
| **Home** [`/`](../src/routes/index.tsx) | Intro and track artwork, Browse challenges, Enter invite code, featured open challenge, How it works, language, legal and admin entry. | The feature card uses public catalogue data. |
| **Catalogue** [`/start`](../src/routes/start.tsx) | Open cards with dates, duration and what counts, upcoming details and reminders, personal builder, play-mode picker, invite and confirmation states. | Signed-in players see their own entry status. The open list can be empty or fail to load. |
| **Invite** [`/c/<code>`](../src/routes/c.$code.tsx) | Event or crew preview, join or sign-in action and eligible recap or Browse links. | Separate invalid, unavailable, upcoming, closed, full and already-joined states. |
| **Sign-in and tour** [`/auth`](../src/routes/auth.tsx) | Google, conditional email sheet, language switch, adult notice, optional Guest, and an interactive preview of Today, Feed, Board, Me and Small Wins. | The five-step preview uses example interactions. Guest uses a separate read-only sample session when configured. |
| **Legal** [`/legal/<document>`](../src/routes/legal.$document.tsx) | Terms and Privacy Policy, with localized navigation. | Public. |
| **Finish your profile** [`/onboarding`](../src/routes/_authenticated/onboarding.tsx) | Display name, handle with availability check, country, language and 18+ confirmation. | First-time profile setup and continuation. Habit choice lives in the challenge flow. |
| **Today** [`/today`](../src/routes/_authenticated/today.tsx) | Challenge header, score breakdown sheet, habit grid, Salat card when assigned, progress and completion feedback, bonus and proof sheets, crew strip, overflow for challenge info, Settings and surrender. | No active challenge → pick next or see history. Day-based introductions, assigned habit types and local-day locks change the controls. |
| **Feed** [`/community`](../src/routes/_authenticated/community.tsx) | Challenge check-in meter, expandable crew preview, new-post composer, paged posts, automatic moments and respect. Includes a Crew switch. | Audience and moderation checks apply. Without an active challenge it can show the previous completion and a pick-next action. |
| **Crew** [`/crew`](../src/routes/_authenticated/crew.tsx) | Create or join sheets, invite/share sheet, sync strip, member check-ins and nudges, activity and a crew post feed. | With an active challenge and no crew, it offers setup. Member data is scoped to the current crew. |
| **Crew details** [`/crew-details`](../src/routes/_authenticated/crew-details.tsx) | Crew score/rank, member progress, invite capacity and code, share and leave. Crew management appears when authorized. | Resolves the caller’s own crew in the active challenge. |
| **Board** [`/ranks`](../src/routes/_authenticated/ranks.tsx) | Challenge, Crew and conditional Country scopes, standings, rank movement, self row, detail sheet, invite and Ghost controls, scoring help. | Private personal challenge → own points and consistency. Below three visible ranked rows the UI uses an early-board view. Country scope needs an official entry and at least ten challenge participants. |
| **Me** [`/profile`](../src/routes/_authenticated/profile.tsx) | Identity, points, country rank when eligible, habit stat, season and Trail preview, badges, Small Wins, Find a Buddy, app tour, Settings, share and More. | No-challenge view emphasizes history and starting. Creator dashboard and Admin links depend on role and screen state. |

### Supporting player screens

| Screen | Interface and main action | Main conditions |
| --- | --- | --- |
| **Settings** [`/settings`](../src/routes/_authenticated/settings.tsx) | Language, weight and distance units, city/prayer method, equipment and dumbbell limit, reminders, notification controls, public-board and faith visibility, birthday, moderation notices, account sign-out and delete. | Optional push depends on the browser and server configuration. Deleting the account uses a confirmation. |
| **Challenge habits** [`/habits`](../src/routes/_authenticated/habits.tsx) | Read-only list of active habit names, what counts and target units. Linked from Settings and the Salat card. | Shared habits are locked while playing. |
| **Challenge History and details** [`/challenges`](../src/routes/_authenticated/challenges.tsx) | History cards and selected detail with status, dates, rules, points, completed/perfect days, consistency, rank, crew and Trail or recap links. | Covers personal, official and creator entries. Uses the player’s own history. |
| **Seasons** [`/seasons`](../src/routes/_authenticated/seasons.tsx) | Official season card, progress, Wrapped shortcut, My Challenges, upcoming reminders and trophy shelf. | Its current-event and activation controls overlap with the catalogue/history flows. Review both surfaces when changing challenge navigation. |
| **Trail** [`/trail`](../src/routes/_authenticated/trail.tsx) | Challenge day grid with participation, missed/future days and lock states, milestones, route to Capsule and back to Today or History. | Supports the active challenge or a selected past challenge from history. |
| **Small Wins** [`/small-wins`](../src/routes/_authenticated/small-wins.tsx) | Pick wins, prefill eligible logged habits, change caption, preview story or square, export or post. | Posting needs an active season and shareable selections, and uses audience checks. Faith wins use the player’s sharing preference. |
| **Wrapped** [`/wrapped`](../src/routes/_authenticated/wrapped.tsx) | Locked, loading, unavailable or finished state. Finished recap has headline stats, highlights and share-card formats. Capsule can appear alongside it. | Signed-in, entry-scoped recap depends on server results and finalization. Sharing filters private faith information. |
| **Time Capsule** [`/capsule`](../src/routes/_authenticated/capsule.tsx) | Write a private note, optionally record audio, confirm sealing, see the locked state, and reopen when eligible. | Owner-only. Server withholds the sealed note and audio until the opening date. |
| **Close My Day** [`/lights-out`](../src/routes/_authenticated/lights-out.tsx) | Daily completion ring, mood, optional tomorrow intention and close confirmation. | Closing a day finalizes it. The note is private and can appear in tomorrow’s flow. |
| **How scoring works** [`/scoring`](../src/routes/_authenticated/scoring.tsx) | Explain habits, bonuses, streaks and shields. Adjust habit count, completions, streak and bonus inputs in a calculator. | Uses a server preview and has no impact on saved scores. Today also has a short scoring sheet. |
| **Lift** [`/lift`](../src/routes/_authenticated/lift.tsx) | Exercise cards filtered by equipment, weight/reps inputs, comparison to the previous saved day, and save. | Reuses Settings equipment. A saved exercise/day is editable. Verified beats can contribute to rewards, with repeat-save protection. Train still supports a normal one-tap check-in. |
| **Detox** [`/detox`](../src/routes/_authenticated/detox.tsx) | Phone-free timer, screen-time proof and weekly savings, plus an optional buddy duel. | Timer requires elapsed server time and visible-page heartbeats. Leaving or hiding the page can break it. Screen-time evidence is private and weekly savings use logged days. |
| **Boss Fight** [`/boss`](../src/routes/_authenticated/boss.tsx) | Weekly Boss target, progress, levels and reward, hit amount or goal-specific action, undo/reset where eligible, country progress and contributors. | Needs a configured Boss. Can be disabled by a feature flag. Server checks hit, time and one-time reward rules. |
| **Find a Buddy** [`/buddies`](../src/routes/_authenticated/buddies.tsx) | Age gate, Browse and Invites tabs, filtered match cards, incoming/outgoing and paired states, safety actions. | Requires an active challenge, adult eligibility and feature availability. |
| **Creator Challenge** [`/create-challenge`](../src/routes/_authenticated/create-challenge.tsx) | Request or pending screen for players. Builder for eligible creators/admins with details, habit design, preview, creation confirmation and invite share. | Creator role or eligible admin. Creator approval and public featuring are admin workflows. |

### Habit interactions on Today

| Habit control | What the player does | Examples |
| --- | --- | --- |
| **Tap to mark** | Toggle done/undone. Windowed variants accept marks during their configured local hours. | Train, journal, no-spend day, no sugar, wake up early. |
| **Count or measure** | Take the full-target shortcut or enter an amount. Screen-time-under-limit uses actual minutes. | Steps, pages, water, sleep hours, distance, focus blocks, push-ups. |
| **Timed session** | Start the timer, keep the page visible as required, then save when the target is met or cancel. | Plank, mobility, meditation. |
| **Clean day or slip** | Use a dedicated choice sheet to confirm a clean day or log a slip. The template controls the allowed window. | Smoke-free day, no energy drinks. |
| **Salat** | Set a city if missing, see prayer names and timing, mark individual prayers, undo within ten minutes. | The server uses cached timing for on-time versus late credit. |
| **Specialist flow** | Open Detox directly from its tile, or open Lift from the Train detail sheet. | Phone-free timer, private screen-time proof, exercise logs. |

The runtime library includes similarly named options with different rules. For example, the personal picker showed two **Sleep before midnight** entries and a separate **Sleep 7 hours** entry. Winter Arc used the seven-hour count habit alongside Train and Read 10 pages during the local walkthrough. [Today controls](../src/routes/_authenticated/today.tsx) · [Habit template and timer rules](../drizzle/migrations/0065_habit_library_and_timers.sql) · [Prayer rules](../drizzle/migrations/0061_mark_prayer.sql) · [Winter Arc habit definitions](../drizzle/migrations/0070_winter_arc_sleep7_seed.sql)

### Admin screens

All sections live under [`/admin`](../src/routes/_authenticated/admin.tsx). The dashboard uses a sidebar or mobile drawer, tables and edit sheets. It has real/sample data controls. An unauthorized account sees access denied.

| Admin section | What it exposes and controls |
| --- | --- |
| **Overview** | Selected season, summary KPIs and activity charts. |
| **Seasons** | Official-event dashboard with draft/publish, schedule and prescribed habits. Legacy season/Boss tools and Boss editors also live here. A published official event’s dates and habits are locked once it starts or has enrollment. |
| **Moderation** | Reported posts, keep/remove/ban actions, link and language word filters, and global appeal review. |
| **Users** | Search, inspect player detail, change roles, ban/unban, reset streak or delete when allowed. |
| **Creators** | Review creator applicants, manage creator records, approve or feature creator challenges and reach scoped community management. |
| **Crews** | Inspect crews/members and challenge ownership/audience, use scoped community management, disband eligible crews or challenges. |
| **Habits** | Add, edit and archive templates with targets, units, ordering and faith status. |
| **Anti-cheat** | Inspect suspicious activity, mark reviewed, reset an eligible score day or ban. |
| **Broadcast** | Create/edit scheduled, targeted announcements. |
| **Feature flags** | Toggle configurable feature settings. Verify each setting’s runtime integration before using the list to infer what players can access. |
| **Demo data** | Seed, clear or reseed isolated demo data, see sample counts and guest activity. |
| **Audit** | Read recorded actor, action, target, payload and timestamp. |

[Section list](../src/lib/admin-rules.ts) · [Official event editor](../src/components/lezgo/admin/official-events.tsx) · [Official event guards](../drizzle/migrations/0072_official_event_dashboard.sql) · [Admin audit and actions](../drizzle/migrations/0024_admin_audit_and_demo_controls.sql)

### Features across screens

| Feature | Where it appears and what controls it |
| --- | --- |
| **In-app inbox and browser notifications** | Header bell and Settings. Categories cover daily/prayer prompts, streak risk, nudge, crew, buddy, reaction, rank, Boss, broadcast and season reminders. Scheduled delivery and device push have separate dependencies. [Inbox](../src/components/lezgo/app-status.tsx) · [Notification settings](../src/components/lezgo/launch/notification-settings.tsx) |
| **Proof and privacy** | Today saves an owner-only daily proof, while Feed creates an audience-checked post. Both can set the same daily proof bonus. Feed converts photos to JPEG at a maximum 1280px edge to strip metadata. Today currently uploads the original file to a separate private bucket. Profile, Board, crew stats and share exports respect visibility settings and faith consent. [Today proof](../src/components/lezgo/today/proof-compose.tsx) · [Feed helpers](../src/lib/feed-data.ts) · [Feed composer](../src/components/lezgo/community/compose.tsx) · [Proof scoring](../drizzle/migrations/0052_score_integrity_proof_bonus.sql) |
| **PWA and offline** | Installable app shell and sync feedback where supported. Eligible standard check-ins may queue by player, habit and original day. Sync verifies the same user and stops replaying expired entries. Specialized flows have separate requirements. [Offline sync](../src/lib/launch/offline.ts) · [Manifest](../public/manifest.webmanifest) |
| **Moments and badges** | Saved progress can trigger feedback on Today, earned badges on Me and automatic community moments. Milestone claims are once-only. A Boss badge needs a verified Boss result. [Moments](../src/components/lezgo/signature/moments.tsx) · [Challenge events](../src/components/lezgo/community/challenge-event-card.tsx) |
| **Invite previews and discovery** | Public invite metadata, dynamic challenge social card and public sitemap. These support sharing and discovery from outside the app. [Invite preview rules](../src/lib/challenge-preview.functions.ts) · [Share image endpoint](../src/routes/og.challenge.$code.ts) · [Sitemap](../src/routes/sitemap[.]xml.ts) |

## Review priorities

These are product judgments based on flow and interface complexity. Usage and retention data would help decide which optional features to expand or retire.

| Priority | Recommendation | First enhancement or decision |
| --- | --- | --- |
| **1 · Keep and fix first** | Catalogue → playable challenge → first successful check-in → clear feedback. Keep official and personal as the two main choices. | Walk through first-time Google sign-in, a late join, a crew setup failure and the no-active state. Verify that players always know what happened, where they landed and what to do next. |
| **2 · Keep and simplify** | Today, visible habit rules, completion, streak, and a single clear way to understand progress. | Compare day 1, day 3 and day 5. Make the score and next habit easy to read before optional mechanics. Distinguish similarly named habits by their action or rule. |
| **3 · Consolidate** | Catalogue, Seasons, Challenge History, Trail and Wrapped currently give players several ways to answer related questions. | Give **Browse** the discovery job and **Challenge History** the record of joined challenges. Review which current-season controls belong on the active challenge detail and which links should lead there. Use Trail for daily history and Wrapped for a finished recap. |
| **4 · Keep with clearer eligibility** | Crew is the social support layer for a shared challenge. The personal challenge is a separate private experience. | Today renders a crew strip for every active challenge, including the private flow, and the common shell still exposes Feed. Test those prompts against the private experience. Verify membership, empty states, nudge and invite recovery for a solo shared player, crew member and owner. |
| **5 · Simplify proof and sharing** | Today proof, Feed proof, profile share, Small Wins and Wrapped are several sharing surfaces. | Route Today photos through the same metadata-stripping step as Feed. Explain that Today proof stays private, while Feed proof follows its selected audience, and show when each can earn points. Review whether Small Wins needs a prominent daily entry once that is clear. |
| **6 · Defer expansion** | Weekly Bosses, dare/spin, Detox duels, Lift progression, Buddy matching, Capsule audio and additional export formats. | Keep each available if it serves its current audience. Pause new work on them until the daily loop and crew experience are easy to complete. Use usage evidence for any retirement decision. |
| **Always preserve** | Privacy, consent, scoped moderation and appeals, read-only sample isolation and fair scoring. | Preserve server enforcement while simplifying the player interface. Include admin and ownership boundaries in QA when changing community flows. |

## Walkthrough coverage

- **Observed locally in a browser.** Home, the catalogue and its Winter Arc card, the four shared play choices, private challenge duration and habit selection, the Google-first sign-in screen, the signed-out reminder prompt, all five player tour screens and a practice check-in, and the signed-out Today and Admin redirects. Admin sign-in displayed both Google and email.
- **Mapped from code and migrations.** Profile setup after auth, authenticated player states, guest readiness and write rules, creator and crew owner controls, Admin, all role mutations, and scheduled jobs. The local sign-in run did not surface Guest. Production flags, applied migrations and signed-in UI need a role-specific walkthrough against the intended deployment.
- **Tests.** The repository suite reported 97 passing tests and 109 skipped, including database integration suites. The skipped suites leave database behavior unverified by this run. The review used `main`; deployment instructions distinguish Lovable and the owner-hosted branch, and the local browser used the workspace’s configured backend. [Project branch notes](../AGENTS.md) · [Deployment](../DEPLOY.md)
