import { RouterProvider } from "@tanstack/react-router";
import { StrictMode } from "react";
import { createRoot } from "react-dom/client";

import { liftBootSplash } from "@/lib/bootSplash";
import router from "@/router";

import "@/styles.css";

const root = document.getElementById("root");

if (!root) {
  throw new Error("Root element not found");
}

// Fade the boot splash once the first route has resolved, a frame later so the
// screen it uncovers has painted
const unsubscribe = router.subscribe("onResolved", () => {
  unsubscribe();
  requestAnimationFrame(() => liftBootSplash());
});

createRoot(root).render(
  <StrictMode>
    <RouterProvider router={router} />
  </StrictMode>,
);
