import { describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import { FitHeading } from "@/components/lezgo/fit-heading";

describe("designed headings never overflow", () => {
  it("shrinks again when the rendered line is wider than the canvas estimate", async () => {
    // Canvas says the line fits (280px), but the real layout renders it at 360px in 300px.
    vi.stubGlobal("ResizeObserver", class { observe() {} disconnect() {} });
    Object.defineProperty(document, "fonts", { value: { ready: Promise.resolve() }, configurable: true });
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue({
      font: "",
      measureText: () => ({ width: 280 }),
    } as unknown as CanvasRenderingContext2D);
    vi.spyOn(HTMLElement.prototype, "clientWidth", "get").mockReturnValue(300);
    vi.spyOn(HTMLElement.prototype, "scrollWidth", "get").mockImplementation(function (this: HTMLElement) {
      const size = parseFloat((this.parentElement as HTMLElement | null)?.style.fontSize ?? "60");
      return Math.round((360 * size) / 60);
    });
    render(<FitHeading text={"De petites habitudes.\nDe vrais progrès."} requestedSize={60} className="h" />);
    await waitFor(() => expect(parseFloat(screen.getByRole("heading").style.fontSize)).toBeLessThan(60));
    expect(parseFloat(screen.getByRole("heading").style.fontSize)).toBe(50);
  });
});
