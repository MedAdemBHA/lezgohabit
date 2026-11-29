import { useTranslation } from "react-i18next";
import { Avatar, Num } from "../ui";
import type { TeamSummary } from "@/lib/teams";

/** T7: the team's own numbers, from shared habits only (team_summary on the server). */
export function TeamPanel({ summary }: { summary: TeamSummary }) {
  const { t } = useTranslation();
  return (
    <section className="app-surface space-y-3 p-4" aria-labelledby="team-panel-title">
      <div className="flex items-baseline justify-between gap-2">
        <h2 id="team-panel-title" className="app-section-title">
          {t("teams.panelTitle")}
        </h2>
        <Num className="text-[14px] font-bold">
          {t("teams.daysTogether", { n: summary.days_together, total: summary.days_played })}
        </Num>
      </div>
      <ul className="space-y-2">
        {summary.members.map((m) => (
          <li key={m.user_id} className="flex items-center gap-3">
            <Avatar id={m.user_id} name={m.name} url={m.avatar_url} size={32} />
            <span className="min-w-0 flex-1 truncate font-bold">{m.name}</span>
            <Num className="text-[14px] font-bold">
              {t("teams.consistency", { n: Math.round(Number(m.consistency) || 0) })}
            </Num>
          </li>
        ))}
      </ul>
      <p className="text-[12px] font-semibold text-design-muted">{t("teams.sharedOnly")}</p>
    </section>
  );
}
