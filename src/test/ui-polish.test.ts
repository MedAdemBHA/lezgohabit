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

describe("one of something is singular everywhere", () => {
  const en = i18n.getFixedT("en");
  const fr = i18n.getFixedT("fr");
  const ar = i18n.getFixedT("ar");
  it.each([
    ["batch8.away", { n: 1, count: 1 }, "1 day away", "Dans 1 jour"],
    ["batch8.finish", { n: 1, count: 1 }, "Finish strong — 1 day left", "Finis fort — encore 1 jour"],
    ["batch8.riskTitle", { n: 1, count: 1 }, "1 habit left.", "Encore 1 habitude."],
    ["batch6.members", { n: 1, count: 1 }, "1 member", "1 membre"],
    ["ranks.members", { n: 1, count: 1 }, "1 member", "1 membre"],
  ])("%s", (key, opts, enOne, frOne) => {
    expect(en(key, opts)).toBe(enOne);
    expect(fr(key, opts)).toBe(frOne);
    expect(en(key, { ...opts, n: 3, count: 3 })).not.toBe(enOne);
  });
  it("no '(s)' shortcuts and Arabic singular for one", () => {
    expect(en("batch8.behind", { handle: "@sami", n: 1, count: 1 })).toBe("@sami is 1 day behind.");
    expect(en("batch8.behind", { handle: "@sami", n: 2, count: 2 })).toBe("@sami is 2 days behind.");
    expect(ar("batch8.riskTitle", { n: 1, count: 1 })).toBe("بقيت عادة واحدة.");
    expect(en("ux.habitsDone", { done: 0, total: 1, count: 1 })).toBe("0 of 1 habit today");
  });
});
