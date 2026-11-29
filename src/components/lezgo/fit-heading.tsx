import { useEffect, useRef, useState } from "react";
/** Shrink only overflowing designed lines; keep their explicit line breaks in every language. */
export function FitHeading({
  text,
  requestedSize,
  className,
  id,
  useCssInitialSize = false,
}: {
  text: string;
  requestedSize: number;
  className: string;
  id?: string;
  useCssInitialSize?: boolean;
}) {
  const ref = useRef<HTMLHeadingElement>(null);
  const [size, setSize] = useState<number>();
  // Learned from the real layout: how much smaller than the canvas estimate the text must be
  // (the estimate can miss letter spacing, the final weight or a web font that loads late).
  const correction = useRef(1);
  const pending = useRef<number | null>(null);

  useEffect(() => {
    const heading = ref.current;
    if (!heading) return;
    let disposed = false;

    // Measure the rendered lines; shrink (and remember by how much) if one still overflows.
    const check = () => {
      pending.current = null;
      if (disposed) return;
      const lines = Array.from(heading.children) as HTMLElement[];
      const widest = Math.max(0, ...lines.map((line) => line.scrollWidth));
      const current = parseFloat(heading.style.fontSize) || requestedSize;
      if (widest > heading.clientWidth + 1 && heading.clientWidth > 0) {
        const ratio = heading.clientWidth / widest;
        correction.current *= ratio;
        setSize(Math.max(12, Math.floor(current * ratio)));
        schedule();
      }
    };
    const schedule = () => {
      if (pending.current !== null) cancelAnimationFrame(pending.current);
      pending.current = requestAnimationFrame(check);
    };

    const fit = () => {
      if (disposed) return;
      const context = document.createElement("canvas").getContext("2d");
      if (context) {
        context.font = `800 ${requestedSize}px ${getComputedStyle(heading).fontFamily}`;
        const widest = Math.max(...text.split("\n").map((line) => context.measureText(line).width));
        const estimate =
          widest > heading.clientWidth ? (requestedSize * heading.clientWidth) / widest : requestedSize;
        setSize(Math.floor(estimate * correction.current));
      }
      // Always verify on the real layout after a fit, including after the web font loads.
      schedule();
    };

    const observer = new ResizeObserver(fit);
    observer.observe(heading);
    void document.fonts.ready.then(fit);
    fit();
    return () => {
      disposed = true;
      observer.disconnect();
      if (pending.current !== null) cancelAnimationFrame(pending.current);
    };
  }, [text, requestedSize]);

  return (
    <h1
      id={id}
      ref={ref}
      className={className}
      data-fitted={size !== undefined || undefined}
      style={{ fontSize: size ?? (useCssInitialSize ? undefined : requestedSize) }}
    >
      {text.split("\n").map((line, i) => (
        <span className="block whitespace-nowrap" key={i}>
          {line}
        </span>
      ))}
    </h1>
  );
}
