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
  // Learned from the real layout: how much smaller than the canvas estimate the text must be.
  const correction = useRef(1);
  useEffect(() => {
    const heading = ref.current;
    if (!heading) return;
    let disposed = false;
    const fit = () => {
      if (disposed) return;
      const context = document.createElement("canvas").getContext("2d");
      if (!context) return;
      context.font = `800 ${requestedSize}px ${getComputedStyle(heading).fontFamily}`;
      const widest = Math.max(...text.split("\n").map((line) => context.measureText(line).width));
      const estimate =
        widest > heading.clientWidth ? (requestedSize * heading.clientWidth) / widest : requestedSize;
      setSize(Math.floor(estimate * correction.current));
    };
    const observer = new ResizeObserver(fit);
    observer.observe(heading);
    void document.fonts.ready.then(fit);
    fit();
    return () => {
      disposed = true;
      observer.disconnect();
    };
  }, [text, requestedSize]);
  // Second pass on the real layout: canvas measurement can miss the final weight, letter
  // spacing or a late font swap, so shrink further if a rendered line still overflows.
  useEffect(() => {
    const heading = ref.current;
    if (!heading || size === undefined) return;
    const lines = Array.from(heading.children) as HTMLElement[];
    const widest = Math.max(0, ...lines.map((line) => line.scrollWidth));
    if (widest > heading.clientWidth + 1) {
      const ratio = heading.clientWidth / widest;
      correction.current *= ratio;
      setSize(Math.max(12, Math.floor(size * ratio)));
    }
  }, [size]);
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
