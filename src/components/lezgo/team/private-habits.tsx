import { useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useTranslation } from "react-i18next";
import { Lock, Plus, X } from "lucide-react";
import { toast } from "sonner";
import { HabitIcon } from "../habit-icon";
import { habitName } from "../today/habit-tile";
import { BottomSheet, StickerButton } from "../ui";
import { errKey, templatesQuery, type UserHabit } from "@/lib/data";
import { loc } from "@/lib/i18n";
import { addPrivateHabit, isPrivateHabit, removePrivateHabit } from "@/lib/teams";

/**
 * T5: in a team, add personal habits that stay private. They count for the player's own score
 * and streak, never the team's, and never appear in team views, exports or share cards.
 */
export function PrivateHabits({ habits }: { habits: UserHabit[] }) {
  const { t, i18n } = useTranslation();
  const qc = useQueryClient();
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState("");
  const templates = useQuery({ ...templatesQuery, enabled: open });
  const mine = habits.filter(isPrivateHabit);
  const taken = new Set(habits.map((h) => h.template?.key));
  const full = habits.length >= 6;

  async function run(id: string, action: () => Promise<void>) {
    setBusy(id);
    try {
      await action();
      await qc.invalidateQueries();
    } catch (e) {
      toast(errKey(e) === "max_habits" ? t("teams.privateFull") : t("common.error"));
    } finally {
      setBusy("");
    }
  }

  return (
    <>
      <button type="button" className="app-row-link" onClick={() => setOpen(true)}>
        <Lock size={16} aria-hidden="true" />
        {mine.length ? t("teams.privateCount", { n: mine.length }) : t("teams.privateAdd")}
        <Plus size={18} className="ms-auto" aria-hidden="true" />
      </button>
      <BottomSheet open={open} onClose={() => setOpen(false)} title={t("teams.privateTitle")}>
        <p className="mb-3 text-[14px] font-semibold">{t("teams.privateBody")}</p>
        {mine.length > 0 && (
          <ul className="mb-4 space-y-2">
            {mine.map((h) => (
              <li
                key={h.id}
                className="flex items-center gap-2 rounded-[14px] bg-card p-2 sticker-border"
              >
                <HabitIcon habitKey={h.template?.key} name={h.template?.icon} className="size-7" />
                <span className="flex-1 font-bold">{habitName(h, t, i18n.language)}</span>
                <button
                  type="button"
                  aria-label={t("teams.privateRemove", { name: habitName(h, t, i18n.language) })}
                  disabled={!!busy}
                  onClick={() => void run(h.id, () => removePrivateHabit(h.id))}
                  className="p-2"
                >
                  <X size={18} aria-hidden="true" />
                </button>
              </li>
            ))}
          </ul>
        )}
        {full ? (
          <p className="font-semibold">{t("teams.privateFull")}</p>
        ) : (
          <div className="grid grid-cols-2 gap-2">
            {(templates.data ?? [])
              .filter((tpl) => tpl.key !== "custom" && !taken.has(tpl.key))
              .map((tpl) => (
                <StickerButton
                  key={tpl.key}
                  variant="secondary"
                  size="sm"
                  className="justify-start"
                  disabled={!!busy}
                  onClick={() => void run(tpl.key, () => addPrivateHabit(tpl.key))}
                >
                  <HabitIcon habitKey={tpl.key} name={tpl.icon} className="size-6 shrink-0" />
                  <span className="truncate">{loc(tpl.name, i18n.language)}</span>
                </StickerButton>
              ))}
          </div>
        )}
      </BottomSheet>
    </>
  );
}
