#!/usr/bin/env bun
/**
 * Fail before upload when a signed IPA claims an entitlement its embedded
 * provisioning profile does not grant (iOS kills such an app at launch).
 *
 * Usage (macOS, after a signed `tauri ios build`):
 *   bun ios:check-entitlements src-tauri/gen/apple/build/arm64/<App>.ipa
 */
import { execFileSync } from "node:child_process";
import { mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { entitlementMismatches } from "./lib/entitlements";

import type { Entitlements } from "./lib/entitlements";

const ipa = process.argv[2];
if (!ipa) {
  console.error("usage: bun scripts/checkIosEntitlements.ts <path/to/app.ipa>");
  process.exit(1);
}

const run = (cmd: string, args: string[], input?: string) =>
  execFileSync(cmd, args, { encoding: "utf8", input, maxBuffer: 1 << 26 });

/** An XML plist on stdin, as JSON */
const plistToJson = (xml: string): unknown =>
  JSON.parse(run("plutil", ["-convert", "json", "-o", "-", "-"], xml));

/**
 * One key of an XML plist on stdin, as JSON. A provisioning profile also holds
 * dates and certificate data, which JSON cannot represent, so pull out just the
 * entitlements
 */
const plistKeyToJson = (xml: string, key: string): unknown =>
  JSON.parse(run("plutil", ["-extract", key, "json", "-o", "-", "-"], xml));

const dir = mkdtempSync(join(tmpdir(), "ipa-"));
try {
  run("unzip", ["-q", ipa, "-d", dir]);
  const payload = join(dir, "Payload");
  const appName = readdirSync(payload).find((name) => name.endsWith(".app"));
  if (!appName) throw new Error(`no .app inside ${ipa}`);
  const app = join(payload, appName);

  const appEntitlements = plistToJson(
    run("codesign", ["-d", "--entitlements", "-", "--xml", app]),
  ) as Entitlements;
  const profileEntitlements = plistKeyToJson(
    run("security", ["cms", "-D", "-i", join(app, "embedded.mobileprovision")]),
    "Entitlements",
  ) as Entitlements;

  console.warn("App entitlements:", JSON.stringify(appEntitlements, null, 2));
  console.warn(
    "Profile entitlements:",
    JSON.stringify(profileEntitlements, null, 2),
  );

  const mismatches = entitlementMismatches(
    appEntitlements,
    profileEntitlements,
  );
  if (mismatches.length > 0) {
    for (const line of mismatches) console.error(`::error::${line}`);
    console.error(
      "The app claims entitlements its provisioning profile does not grant, so iOS would kill it at launch",
    );
    process.exit(1);
  }
  console.warn("Entitlements match the provisioning profile");
} finally {
  rmSync(dir, { recursive: true, force: true });
}
