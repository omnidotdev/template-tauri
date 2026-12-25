/**
 * Boot splash: the cover index.html paints from the first frame, before any
 * JavaScript runs.
 *
 * A Tauri app is a pure client render, so a cold start on a phone shows an
 * empty page for a second or more while the bundle loads, then the first
 * screen pops in all at once (worse on Android, whose webview boots slowly).
 * The splash covers that and fades out once the router has resolved the first
 * route, so the app's first screen fades in instead of jumping into view.
 * index.html also removes it after a few seconds if the app never boots, so a
 * broken bundle can't trap the user on it
 */

export const BOOT_SPLASH_ID = "boot-splash";
/** Keep in step with the #boot-splash transition in index.html */
export const BOOT_SPLASH_FADE_MS = 300;
const HIDE_CLASS = "boot-splash-hide";

type SplashElement = {
  classList: { add: (name: string) => void };
  remove: () => void;
};

type SplashHost = {
  getElementById: (id: string) => SplashElement | null;
};

/** Fade the boot splash out, then drop it from the page */
export const liftBootSplash = (
  host: SplashHost = document,
  schedule: (run: () => void, ms: number) => unknown = setTimeout,
): void => {
  const splash = host.getElementById(BOOT_SPLASH_ID);
  if (!splash) return;

  splash.classList.add(HIDE_CLASS);
  schedule(() => splash.remove(), BOOT_SPLASH_FADE_MS);
};
