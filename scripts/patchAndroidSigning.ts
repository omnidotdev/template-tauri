#!/usr/bin/env bun
/**
 * Apply release signing to the generated Android project.
 *
 * `tauri android init` regenerates `src-tauri/gen/android` from scratch (the dir
 * is gitignored) and the generated project has no release signingConfig, so a
 * release build would be unsigned: the Play Store rejects it and a device or
 * emulator refuses to install it. scripts/prepareAndroid.sh runs this after
 * every init to inject signing from the environment.
 *
 * Reads (all from env, never committed):
 *   ANDROID_KEYSTORE_BASE64     the release keystore, base64
 *   ANDROID_KEYSTORE_PASSWORD   its password (store and key; PKCS12 uses one)
 *   ANDROID_KEY_ALIAS           key alias (default: release)
 *
 * No-op when ANDROID_KEYSTORE_BASE64 is unset, so a local/dev `tauri android
 * build` still works (unsigned). Idempotent: re-running does not double-patch.
 */
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const b64 = process.env.ANDROID_KEYSTORE_BASE64;
if (!b64) {
  console.warn(
    "ANDROID_KEYSTORE_BASE64 not set, leaving the Android build unsigned",
  );
  process.exit(0);
}
const password = process.env.ANDROID_KEYSTORE_PASSWORD ?? "";
const keyAlias = process.env.ANDROID_KEY_ALIAS ?? "release";

const scriptDir = dirname(fileURLToPath(import.meta.url));
const androidRoot = join(scriptDir, "..", "src-tauri", "gen", "android");
const gradlePath = join(androidRoot, "app", "build.gradle.kts");
if (!existsSync(gradlePath)) {
  console.error(
    `patchAndroidSigning: ${gradlePath} missing, run 'tauri android init' first`,
  );
  process.exit(1);
}

// Write the keystore and a properties file the gradle config reads at build time
const keystorePath = join(androidRoot, "release.keystore");
writeFileSync(keystorePath, Buffer.from(b64, "base64"));
writeFileSync(
  join(androidRoot, "keystore.properties"),
  `storeFile=${keystorePath}\nstorePassword=${password}\nkeyAlias=${keyAlias}\nkeyPassword=${password}\n`,
);

let gradle = readFileSync(gradlePath, "utf8");
if (gradle.includes("signingConfigs {")) {
  console.warn(
    "patchAndroidSigning: gradle already has a signingConfig, skipping patch",
  );
  process.exit(0);
}

// Inject a release signingConfig at the top of the android {} block, reading the
// keystore.properties written above (rootProject dir is gen/android)
const signingConfig = `android {
    signingConfigs {
        create("release") {
            val props = Properties().apply {
                val f = rootProject.file("keystore.properties")
                if (f.exists()) f.inputStream().use { load(it) }
            }
            keyAlias = props.getProperty("keyAlias")
            keyPassword = props.getProperty("keyPassword")
            storeFile = props.getProperty("storeFile")?.let { file(it) }
            storePassword = props.getProperty("storePassword")
        }
    }
`;
gradle = gradle.replace("android {\n", signingConfig);

// Point the release build type at that signingConfig
gradle = gradle.replace(
  'getByName("release") {\n',
  'getByName("release") {\n            signingConfig = signingConfigs.getByName("release")\n',
);

writeFileSync(gradlePath, gradle);
console.warn(`patchAndroidSigning: signed release wired (alias ${keyAlias})`);
