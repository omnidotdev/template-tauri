import { TanStackDevtools } from "@tanstack/react-devtools";
import { Outlet, createRootRoute } from "@tanstack/react-router";
import { TanStackRouterDevtoolsPanel } from "@tanstack/react-router-devtools";
import { useEffect } from "react";

import LandscapeGate from "@/components/LandscapeGate";
import Titlebar from "@/components/Titlebar";
import { syncNativeInsets } from "@/lib/nativeInsets";
import { isTauri } from "@/lib/tauri";

/** @knipignore */
export const Route = createRootRoute({
  component: RootComponent,
});

function RootComponent() {
  // Keep the Android shell's measured system-bar insets across reloads, so the
  // layout does not slide under the bars until the shell measures again. A
  // no-op on the web, desktop and iOS, where env(safe-area-inset-*) is accurate
  useEffect(() => {
    if (!isTauri() || !/Android/i.test(navigator.userAgent)) return;

    return syncNativeInsets(document.documentElement);
  }, []);

  return (
    <>
      <LandscapeGate />

      {/* The custom titlebar drives the native window, which only exists in
          the desktop shell */}
      {isTauri() && <Titlebar />}

      <main className={isTauri() ? "main-content" : "min-h-screen"}>
        <Outlet />
      </main>

      {import.meta.env.DEV && (
        <TanStackDevtools
          plugins={[
            {
              name: "Router",
              render: <TanStackRouterDevtoolsPanel />,
              defaultOpen: true,
            },
          ]}
        />
      )}
    </>
  );
}
