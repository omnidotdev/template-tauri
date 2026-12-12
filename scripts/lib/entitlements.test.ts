import { describe, expect, it } from "bun:test";

import { entitlementMismatches } from "./entitlements";

const profile = {
  "application-identifier": "TEAM123.dev.omni.example",
  "com.apple.developer.team-identifier": "TEAM123",
  "keychain-access-groups": ["TEAM123.*", "com.apple.token"],
  "com.apple.developer.associated-domains": "*",
  "aps-environment": "production",
  "get-task-allow": false,
  "beta-reports-active": true,
};

describe("entitlementMismatches", () => {
  it("accepts the entitlements a release build claims", () => {
    const app = {
      "application-identifier": "TEAM123.dev.omni.example",
      "com.apple.developer.team-identifier": "TEAM123",
      "keychain-access-groups": ["TEAM123.dev.omni.example"],
      "com.apple.developer.associated-domains": [
        "applinks:example.omni.dev",
        "webcredentials:example.omni.dev",
      ],
      "aps-environment": "production",
      "get-task-allow": false,
    };

    expect(entitlementMismatches(app, profile)).toEqual([]);
  });

  it("flags an entitlement the profile lacks (a launch crash on device)", () => {
    const { "aps-environment": _, ...withoutPush } = profile;

    expect(
      entitlementMismatches({ "aps-environment": "production" }, withoutPush),
    ).toEqual(["aps-environment: claimed by the app, absent from the profile"]);
  });

  it("flags a value the profile does not grant", () => {
    expect(
      entitlementMismatches({ "aps-environment": "development" }, profile),
    ).toHaveLength(1);
    expect(entitlementMismatches({ "get-task-allow": true }, profile)).toEqual([
      "get-task-allow: app claims true, profile grants false",
    ]);
  });

  it("matches trailing wildcards and lists item by item", () => {
    expect(
      entitlementMismatches(
        { "keychain-access-groups": ["OTHER.dev.omni.example"] },
        profile,
      ),
    ).toHaveLength(1);
    expect(
      entitlementMismatches(
        {
          "com.apple.developer.associated-domains": ["applinks:other.example"],
        },
        {
          "com.apple.developer.associated-domains": [
            "applinks:example.omni.dev",
          ],
        },
      ),
    ).toHaveLength(1);
  });
});
