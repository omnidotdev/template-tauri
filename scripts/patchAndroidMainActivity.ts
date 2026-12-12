#!/usr/bin/env bun
/**
 * Patch the generated Android MainActivity with two fixes the stock Tauri
 * activity lacks.
 *
 * 1. Background visibility. Android keeps the WebView "visible" while the
 *    activity is stopped, so `document.visibilitychange` never fires when the
 *    app goes to the background. Anything keyed on it (applying a downloaded
 *    web update while hidden, pausing timers, flushing state) silently never
 *    runs on Android. Calling `WebView.onPause()` on stop and `onResume()` on
 *    start marks the page hidden without stopping JS. Hooked on stop/start, not
 *    pause/resume, so a dialog or the recents peek does not count as leaving
 *
 * 2. Exact system-bar insets. The app is edge-to-edge, and the Android WebView
 *    derives `env(safe-area-inset-*)` from the display cutout, not the status
 *    and navigation bars, so CSS alone cannot keep content out from under them.
 *    The activity measures the real bars and the on-screen keyboard and sets
 *    `--safe-top`, `--safe-bottom` and `--keyboard-inset` on <html>, then fires
 *    a `native-insets` event. Edge-to-edge Android also ignores `adjustResize`
 *    and the web `visualViewport` does not report the keyboard, so
 *    `--keyboard-inset` is how fixed bottom UI lifts above it. The web side
 *    (src/lib/nativeInsets.ts) keeps the bar values across page reloads
 *
 * `tauri android init` regenerates gen/android (gitignored), so this re-applies
 * after every init (scripts/prepareAndroid.sh runs it). Idempotent: it rewrites
 * MainActivity.kt to a known-good form derived from the existing package, so
 * re-running, or running on a fresh init, is safe
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const ANDROID = "src-tauri/gen/android";

// gen/android is absent until `tauri android init` has run; nothing to patch
let mainActivityPath: string;
try {
  const glob = new Bun.Glob("app/src/main/java/**/MainActivity.kt");
  const match = [...glob.scanSync({ cwd: ANDROID })][0];
  if (!match) {
    console.warn("MainActivity.kt not found under gen/android, skipping patch");
    process.exit(0);
  }
  mainActivityPath = join(ANDROID, match);
} catch {
  console.warn("gen/android not present, skipping MainActivity patch");
  process.exit(0);
}

const existing = readFileSync(mainActivityPath, "utf8");
const pkg = existing.match(/^package\s+([\w.]+)/m)?.[1];
if (!pkg) {
  throw new Error(`Could not read package from ${mainActivityPath}`);
}

const patched = `package ${pkg}

import android.os.Bundle
import android.webkit.WebView
import androidx.activity.enableEdgeToEdge
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

class MainActivity : TauriActivity() {
  private var appWebView: WebView? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    enableEdgeToEdge()
    super.onCreate(savedInstanceState)
  }

  // Tell the page when the app leaves and returns to the screen, so document
  // visibilitychange fires. WebView.onPause marks the page hidden without
  // stopping JS. Stop/start rather than pause/resume, so a dialog or the
  // recents peek does not count as leaving
  override fun onStart() {
    super.onStart()
    appWebView?.onResume()
  }

  override fun onStop() {
    appWebView?.onPause()
    super.onStop()
  }

  // Publish the exact status-bar (top), nav-bar or gesture-pill (bottom) and
  // keyboard insets as CSS vars. The WebView reports env(safe-area-inset-*)
  // from the display cutout only, so the page cannot read these itself.
  // Re-fires on rotation, navigation-mode change and keyboard show/hide
  override fun onWebViewCreate(webView: WebView) {
    appWebView = webView
    ViewCompat.setOnApplyWindowInsetsListener(webView) { _, insets ->
      val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars())
      val ime = insets.getInsets(WindowInsetsCompat.Type.ime())
      val density = resources.displayMetrics.density
      val top = (bars.top / density).toInt()
      val bottom = (bars.bottom / density).toInt()
      // The full IME inset, measured from the true screen bottom (under the
      // nav bar), so UI fixed at bottom:0 rises all the way to the keyboard
      val keyboard = (ime.bottom / density).toInt()
      webView.evaluateJavascript(
        "(function(s){" +
          "s.setProperty('--safe-top','\${top}px');" +
          "s.setProperty('--safe-bottom','\${bottom}px');" +
          "s.setProperty('--keyboard-inset','\${keyboard}px');" +
          "})(document.documentElement.style);" +
          "window.dispatchEvent(new Event('native-insets'));",
        null,
      )
      insets
    }
    ViewCompat.requestApplyInsets(webView)
  }
}
`;

if (existing === patched) {
  console.warn("MainActivity.kt is already patched, nothing to do");
} else {
  writeFileSync(mainActivityPath, patched);
  console.warn(`Patched ${mainActivityPath} (visibility + native insets)`);
}
