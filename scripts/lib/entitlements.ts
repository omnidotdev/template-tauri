/**
 * Compare a signed iOS app's entitlements with the ones its embedded
 * provisioning profile grants.
 *
 * iOS kills an app at launch when it claims an entitlement its profile does not
 * grant. Nothing in the build or the upload catches that: the IPA signs, uploads
 * and passes processing, and only crashes on a device (a typical case is
 * `aps-environment` added for push while the App ID lacks the Push
 * Notifications capability). Checking the pair before upload turns that launch
 * crash into a failed CI step
 */

type Value = string | boolean | number | Value[] | { [key: string]: Value };

export type Entitlements = Record<string, Value>;

/**
 * Whether a profile string grants an app string. The profile may use `*` as a
 * whole-value wildcard or as a trailing wildcard (`TEAMID.*`)
 */
const grantsString = (granted: string, claimed: string): boolean => {
  if (granted === "*") return true;
  if (granted.endsWith("*")) return claimed.startsWith(granted.slice(0, -1));

  return granted === claimed;
};

/** Whether a profile value grants the value the app claims */
const grants = (granted: Value, claimed: Value): boolean => {
  if (typeof granted === "string") {
    if (typeof claimed === "string") return grantsString(granted, claimed);
    // A bare `*` (e.g. associated domains) grants any list of values
    if (granted === "*" && Array.isArray(claimed)) return true;

    return false;
  }

  if (Array.isArray(granted)) {
    const claimedItems = Array.isArray(claimed) ? claimed : [claimed];

    return claimedItems.every((item) =>
      granted.some((grant) => grants(grant, item)),
    );
  }

  return JSON.stringify(granted) === JSON.stringify(claimed);
};

/**
 * Entitlements the app claims that its profile does not grant, one line each.
 * An empty list means the pair is safe to ship
 */
export const entitlementMismatches = (
  app: Entitlements,
  profile: Entitlements,
): string[] =>
  Object.entries(app).flatMap(([key, claimed]) => {
    if (!(key in profile)) {
      return [`${key}: claimed by the app, absent from the profile`];
    }

    const granted = profile[key] as Value;

    return grants(granted, claimed)
      ? []
      : [
          `${key}: app claims ${JSON.stringify(claimed)}, profile grants ${JSON.stringify(granted)}`,
        ];
  });
