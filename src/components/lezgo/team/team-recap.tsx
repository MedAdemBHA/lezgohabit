import { useState } from "react";
import { useNavigate } from "@tanstack/react-router";
import { useQueryClient } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";
import { RotateCcw } from "lucide-react";
import { toast } from "sonner";
import { errKey } from "@/lib/data";
import { teamGoAgain, teamJoinNext, type TeamSummary } from "@/lib/teams";
import { StickerButton } from "../ui";
import { TeamPanel } from "./team-panel";

/** T8: when a round ends, the team recap and one action to go again (or join the next round). */
export function TeamRecap({ seasonId, summary }: { seasonId: string; summary: TeamSummary }) {
  const { t } = useTranslation();
  const qc = useQueryClient();
  const navigate = useNavigate();
  const [busy, setBusy] = useState(false);
  if (!summary.ended) return null;
  async function go() {
    setBusy(true);
    try {
      if (summary.next_code) await teamJoinNext(seasonId);
      else await teamGoAgain(seasonId);
      await qc.invalidateQueries();
      toast(t("teams.nextStarted"));
      await navigate({ to: "/today" });
    } catch (e) {
      toast(errKey(e) === "active_challenge_exists" ? t("teams.activeExists") : t("common.error"));
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="space-y-3">
      <h2 className="app-section-title">{t("teams.recapTitle", { name: summary.name })}</h2>
      <TeamPanel summary={summary} />
      <StickerButton block size="lg" variant="lime" disabled={busy} onClick={() => void go()}>
        <RotateCcw size={18} aria-hidden="true" />
        {t(summary.next_code ? "teams.joinNext" : "teams.goAgain")}
      </StickerButton>
    </div>
  );
}
