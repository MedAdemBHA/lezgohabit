import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import i18n from "@/lib/i18n";

describe("UI polish", () => {
  it("one day is singular, in every language", async () => {
    const fr = i18n.getFixedT("fr");
    expect(fr("socialDesign.streakStat", { n: 1, count: 1 })).toBe("Série de 1 jour");
    expect(fr("socialDesign.streakStat", { n: 7, count: 7 })).toBe("Série de 7 jours");
    expect(fr("todayDesign.days", { count: 1 })).toBe("jour");
    const ar = i18n.getFixedT("ar");
    expect(ar("socialDesign.streakStat", { n: 1, count: 1 })).toBe("سلسلة يوم واحد");
    expect(ar("socialDesign.streakStat", { n: 2, count: 2 })).toBe("سلسلة يومين");
    expect(ar("socialDesign.streakStat", { n: 5, count: 5 })).toBe("سلسلة 5 أيام");
    expect(i18n.getFixedT("en")("socialDesign.streakStat", { n: 1, count: 1 })).toBe("1-day streak");
  });
  it("habit drawings keep their colours inside icon tiles", () => {
    const css = readFileSync("src/styles.css", "utf8");
    expect(css).not.toMatch(/\.habit-icon-box svg \[fill\][^{]*\{\s*fill:var\(--card\)/);
  });
  it("Me offers 'create a challenge' once", () => {
    const src = readFileSync("src/routes/_authenticated/profile.tsx", "utf8");
    // The creator card has its own button; the plain link only shows when there is no card.
    expect(src.match(/!creatorPanel && <Link to="\/create-challenge">/g)?.length).toBe(2);
    expect(src).toMatch(/!creatorPanel && <Link to="\/create-challenge">/);
  });
});
