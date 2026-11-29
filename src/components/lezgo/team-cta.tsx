import { Link } from "@tanstack/react-router";
import { useQuery } from "@tanstack/react-query";
import { teamTypesQuery } from "@/lib/teams";
import { useTranslation } from "react-i18next";
import { ArrowRight } from "lucide-react";
import { CrowdIcon } from "@/components/icons/feature-icons";

/** "Create a team": the primary next step when a player has no active challenge (Phase 5, T10). */
export function TeamCta() {
  const { t } = useTranslation();
  // Shown only once teams exist on the server (migration 0087): no dead button before that.
  const types = useQuery({ ...teamTypesQuery, retry: false });
  if (!types.data?.length) return null;
  return (
    <Link
      to="/team-new"
      className="press flex items-center gap-3 rounded-[20px] bg-lime p-4 sticker-border shadow-hard"
    >
      <CrowdIcon size={40} className="shrink-0" />
      <span className="min-w-0 flex-1">
        <strong className="block text-[18px] font-extrabold">{t("teams.cta")}</strong>
        <span className="block text-[14px] font-semibold">{t("teams.ctaBody")}</span>
      </span>
      <ArrowRight size={20} className="shrink-0 rtl:-scale-x-100" aria-hidden="true" />
    </Link>
  );
}
