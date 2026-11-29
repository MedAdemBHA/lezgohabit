import { createFileRoute, Link, useNavigate } from "@tanstack/react-router";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { useTranslation } from "react-i18next";
import { Check, Copy, Minus, Plus, Share2 } from "lucide-react";
import { toast } from "sonner";
import { AppShell } from "@/components/lezgo/app-shell";
import { PageTitle } from "@/components/lezgo/page-title";
import { HabitIcon } from "@/components/lezgo/habit-icon";
import { shareInvite } from "@/components/lezgo/crew-invite";
import { Field, Num, StickerButton, inputCls } from "@/components/lezgo/ui";
import { challengeLink } from "@/lib/batch6-data";
import { errKey, templatesQuery, useBase } from "@/lib/data";
import { loc } from "@/lib/i18n";
import { pageHead } from "@/lib/page-head";
import {
  TEAM_LENGTHS,
  TEAM_MAX_HABITS,
  TEAM_NAME_MAX,
  TEAM_SIZE,
  createTeam,
  teamInputError,
  teamTypesQuery,
  toggleTeamHabit,
  type CreatedTeam,
  type TeamType,
} from "@/lib/teams";
import { cn } from "@/lib/utils";

export const Route = createFileRoute("/_authenticated/team-new")({
  head: () =>
    pageHead(
      "Create a team · lezgo",
      "Pick your team, your habits and a length, then invite friends.",
    ),
  component: TeamNew,
});

/** Create a team on one screen: type, habits (preset, editable), length and size, then invite. */
function TeamNew() {
  const { t, i18n } = useTranslation();
  const { profile } = useBase();
  const qc = useQueryClient();
  const navigate = useNavigate();
  const types = useQuery(teamTypesQuery);
  const templates = useQuery(templatesQuery);
  const [type, setType] = useState<TeamType | null>(null);
  const [habits, setHabits] = useState<string[]>([]);
  const [days, setDays] = useState<number>(21);
  const [size, setSize] = useState<number>(TEAM_SIZE.default);
  const [name, setName] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [created, setCreated] = useState<CreatedTeam | null>(null);
  const lang = i18n.language;
  const pickable = (templates.data ?? []).filter((tpl) => !tpl.is_faith && tpl.key !== "custom");

  function pickType(next: TeamType) {
    setType(next);
    setHabits(next.habits.filter((key) => pickable.some((tpl) => tpl.key === key)));
    if (!name.trim()) {
      const first = profile?.display_name.trim().split(/\s+/)[0] ?? "";
      setName(
        t("teams.defaultName", { type: loc(next.name, lang), name: first }).slice(0, TEAM_NAME_MAX),
      );
    }
  }

  async function submit() {
    if (!type || busy) return;
    const invalid = teamInputError({ name, habits, days, size });
    if (invalid) {
      setError(t(`teams.invalid.${invalid}`));
      return;
    }
    setBusy(true);
    setError("");
    try {
      const team = await createTeam({ type: type.key, name, days, size, habits });
      await qc.invalidateQueries();
      setCreated(team);
    } catch (e) {
      const key = errKey(e) || (e as { message?: string })?.message || "";
      setError(
        key.includes("active_challenge_exists")
          ? t("teams.activeExists")
          : key.includes("guest_read_only")
            ? t("guest.readOnly", { defaultValue: t("common.error") })
            : t("common.error"),
      );
    } finally {
      setBusy(false);
    }
  }

  if (created) {
    const link = challengeLink(created.code);
    return (
      <AppShell todayLayout>
        <PageTitle text={t("teams.createdTitle")} />
        <p className="font-semibold">{t("teams.createdBody", { days: created.days })}</p>
        <div className="rounded-[18px] bg-lime p-4 text-center sticker-border shadow-hard">
          <Num className="text-[36px] font-bold tracking-[0.25em]">{created.code}</Num>
          <p className="mt-1 break-all text-[14px] font-bold">
            <bdi dir="ltr">{link}</bdi>
          </p>
        </div>
        <div className="grid grid-cols-2 gap-3">
          <StickerButton
            variant="secondary"
            onClick={async () => {
              await navigator.clipboard.writeText(link);
              toast(t("crew.copied"));
            }}
          >
            <Copy className="size-5" aria-hidden="true" />
            {t("crew.copy")}
          </StickerButton>
          <StickerButton onClick={() => void shareInvite(created.code, t)}>
            <Share2 className="size-5" aria-hidden="true" />
            {t("crew.shareBtn")}
          </StickerButton>
        </div>
        <StickerButton block variant="lime" onClick={() => void navigate({ to: "/today" })}>
          {t("teams.goToday")}
        </StickerButton>
      </AppShell>
    );
  }

  return (
    <AppShell todayLayout>
      <PageTitle text={t("teams.title")} />
      <p className="font-semibold">{t("teams.subtitle")}</p>

      <section aria-labelledby="team-type" className="space-y-2">
        <h2 id="team-type" className="section-label">
          {t("teams.typeStep")}
        </h2>
        <div className="grid grid-cols-2 gap-3">
          {(types.data ?? []).map((tt) => (
            <button
              key={tt.key}
              type="button"
              aria-pressed={type?.key === tt.key}
              onClick={() => pickType(tt)}
              className={cn(
                "press min-h-[92px] rounded-[18px] p-3 text-start sticker-border",
                type?.key === tt.key ? "bg-lime shadow-hard-sm" : "bg-card",
              )}
            >
              <strong className="block text-[17px] font-extrabold">{loc(tt.name, lang)}</strong>
              <span className="block text-[13px] font-semibold">{loc(tt.blurb, lang)}</span>
            </button>
          ))}
        </div>
        {types.isError && <p>{t("common.error")}</p>}
      </section>

      {type && (
        <>
          <section aria-labelledby="team-habits" className="space-y-2">
            <h2 id="team-habits" className="section-label">
              {t("teams.habitsStep", { n: habits.length, max: TEAM_MAX_HABITS })}
            </h2>
            <div className="grid grid-cols-2 gap-2">
              {pickable.map((tpl) => {
                const on = habits.includes(tpl.key);
                return (
                  <button
                    key={tpl.key}
                    type="button"
                    aria-pressed={on}
                    disabled={!on && habits.length >= TEAM_MAX_HABITS}
                    onClick={() => setHabits((h) => toggleTeamHabit(h, tpl.key))}
                    className={cn(
                      "press flex min-h-[56px] items-center gap-2 rounded-[14px] px-2 text-start sticker-border disabled:opacity-40",
                      on ? "bg-lime" : "bg-card",
                    )}
                  >
                    <HabitIcon habitKey={tpl.key} name={tpl.icon} className="size-7 shrink-0" />
                    <span className="min-w-0 flex-1 text-[14px] font-bold leading-tight">
                      {loc(tpl.name, lang)}
                    </span>
                    {on && <Check size={16} aria-hidden="true" />}
                  </button>
                );
              })}
            </div>
            <p className="text-[13px] font-semibold text-design-muted">{t("teams.faithNote")}</p>
          </section>

          <section aria-labelledby="team-length" className="space-y-2">
            <h2 id="team-length" className="section-label">
              {t("teams.lengthStep")}
            </h2>
            <div className="flex flex-wrap gap-2">
              {TEAM_LENGTHS.map((n) => (
                <StickerButton
                  key={n}
                  size="sm"
                  variant={days === n ? "lime" : "secondary"}
                  aria-pressed={days === n}
                  onClick={() => setDays(n)}
                >
                  {t("teams.days", { n })}
                </StickerButton>
              ))}
            </div>
          </section>

          <section aria-labelledby="team-size" className="space-y-2">
            <h2 id="team-size" className="section-label">
              {t("teams.sizeStep")}
            </h2>
            <div className="flex items-center gap-4">
              <StickerButton
                variant="secondary"
                aria-label={t("todayDesign.decrease")}
                disabled={size <= TEAM_SIZE.min}
                onClick={() => setSize((s) => Math.max(TEAM_SIZE.min, s - 1))}
              >
                <Minus />
              </StickerButton>
              <Num className="min-w-[90px] text-center text-[22px] font-bold">
                {t("teams.people", { n: size })}
              </Num>
              <StickerButton
                variant="secondary"
                aria-label={t("todayDesign.increase")}
                disabled={size >= TEAM_SIZE.max}
                onClick={() => setSize((s) => Math.min(TEAM_SIZE.max, s + 1))}
              >
                <Plus />
              </StickerButton>
            </div>
          </section>

          <Field label={t("teams.nameLabel")}>
            <input
              className={inputCls}
              value={name}
              maxLength={TEAM_NAME_MAX}
              onChange={(e) => setName(e.target.value)}
            />
          </Field>

          {error && (
            <p role="alert" className="rounded-[14px] bg-yellow p-3 font-bold sticker-border">
              {error}
              {error === t("teams.activeExists") && (
                <Link to="/challenges" search={{ season: "" }} className="mt-1 block underline">
                  {t("challengeHistory.openHistory")}
                </Link>
              )}
            </p>
          )}

          <StickerButton
            block
            size="lg"
            variant="lime"
            disabled={busy || !habits.length}
            onClick={() => void submit()}
          >
            {t(busy ? "common.loading" : "teams.create")}
          </StickerButton>
        </>
      )}
    </AppShell>
  );
}
