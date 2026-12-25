import { describe, expect, it } from "bun:test";

import {
  BOOT_SPLASH_FADE_MS,
  BOOT_SPLASH_ID,
  liftBootSplash,
} from "./bootSplash";

const createSplash = () => {
  const classes = new Set<string>();
  let removed = false;

  return {
    element: {
      classList: { add: (name: string) => classes.add(name) },
      remove: () => {
        removed = true;
      },
    },
    classes,
    isRemoved: () => removed,
  };
};

describe("liftBootSplash", () => {
  it("fades the splash out before removing it", () => {
    const splash = createSplash();
    const scheduled: { run: () => void; ms: number }[] = [];

    liftBootSplash(
      {
        getElementById: (id) => (id === BOOT_SPLASH_ID ? splash.element : null),
      },
      (run, ms) => scheduled.push({ run, ms }),
    );

    expect(splash.classes.has("boot-splash-hide")).toBe(true);
    expect(splash.isRemoved()).toBe(false);
    expect(scheduled).toHaveLength(1);
    expect(scheduled[0]?.ms).toBe(BOOT_SPLASH_FADE_MS);

    scheduled[0]?.run();
    expect(splash.isRemoved()).toBe(true);
  });

  it("does nothing once the splash is gone", () => {
    const scheduled: unknown[] = [];

    liftBootSplash({ getElementById: () => null }, (run) =>
      scheduled.push(run),
    );

    expect(scheduled).toHaveLength(0);
  });
});
