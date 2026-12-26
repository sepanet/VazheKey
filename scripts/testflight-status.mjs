// Read only the requested build for this app. Never print tokens or raw responses.
import { sign } from "node:crypto";
import { appendFileSync } from "node:fs";

const env = process.env;
const bundle = env.APPLE_BUNDLE_ID || "com.sepanet.VazheKey";
const build = env.BUILD_NUMBER || "";
if (!/^\d+(\.\d+){0,2}$/.test(build)) throw new Error("Provide a numeric build number.");
if (!env.ASC_KEY_ID || !env.ASC_ISSUER_ID || !env.ASC_PRIVATE_KEY) {
  throw new Error("Missing App Store Connect credentials.");
}

const encode = value => Buffer.from(JSON.stringify(value)).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const header = encode({ alg: "ES256", kid: env.ASC_KEY_ID, typ: "JWT" });
const claims = encode({ iss: env.ASC_ISSUER_ID, iat: now, exp: now + 300, aud: "appstoreconnect-v1" });
const payload = header + "." + claims;
const signature = sign("sha256", Buffer.from(payload), {
  key: env.ASC_PRIVATE_KEY, dsaEncoding: "ieee-p1363",
});
const token = payload + "." + signature.toString("base64url");
delete env.ASC_PRIVATE_KEY;

async function get(path, filters = {}) {
  const url = new URL("https://api.appstoreconnect.apple.com/v1/" + path);
  url.search = new URLSearchParams(filters);
  const response = await fetch(url, {
    method: "GET", headers: { Authorization: "Bearer " + token },
    redirect: "error", signal: AbortSignal.timeout(30000),
  });
  if (!response.ok) throw new Error(path + " returned HTTP " + response.status);
  return response.json();
}

const apps = await get("apps", { "filter[bundleId]": bundle, "fields[apps]": "bundleId" });
const app = apps.data.find(a => a.attributes.bundleId === bundle);
if (!app) throw new Error("No matching app visible to this key.");
const builds = await get("builds", {
  "filter[app]": app.id, "filter[version]": build,
  include: "buildBetaDetail,preReleaseVersion,buildBundles",
  "fields[buildBundles]": "bundleType,minimumOsVersion,isIosBuildMacAppStoreCompatible",
  sort: "-uploadedDate", limit: "1",
});
const current = builds.data[0];
if (!current) throw new Error("Build not visible yet. Retry after Apple finishes ingestion.");
const related = type => builds.included?.find(row => row.type === type)?.attributes;
const detail = related("buildBetaDetails");
const release = related("preReleaseVersions");
const version = release?.version;
const main = builds.included?.find(row => row.type === "buildBundles" && row.attributes.bundleType === "APP");

// Do not log account identities, group names, device identifiers or raw API responses.
const availability = [];
async function report(label, read) {
  try {
    await read();
  } catch (error) {
    const status = error.message.match(/HTTP [0-9]{3}/)?.[0] || "unavailable";
    availability.push(label + ": " + status);
  }
}

if (main) {
  availability.push("Apple Silicon Mac compatibility: " + (main.attributes.isIosBuildMacAppStoreCompatible ?? "unknown"));
  await report("Device variants", async () => {
    const sizes = await get("buildBundles/" + main.id + "/buildBundleFileSizes", {
      "fields[buildBundleFileSizes]": "deviceModel", limit: "200",
    });
    const phones = new Set(sizes.data.map(row => row.attributes.deviceModel).filter(name => /^iPhone/i.test(name)));
    availability.push("iPhone models with install sizes: " + phones.size + (sizes.links?.next ? " (first page)" : ""));
  });
}

await report("Internal groups", async () => {
  const groups = await get("apps/" + app.id + "/betaGroups", {
    "fields[betaGroups]": "isInternalGroup,hasAccessToAllBuilds,iosBuildsAvailableForAppleSiliconMac",
    limit: "200",
  });
  const internal = groups.data.filter(group => group.attributes.isInternalGroup);
  const linked = await get("builds/" + current.id, {
    include: "betaGroups", "fields[betaGroups]": "isInternalGroup",
  });
  const enabled = internal.filter(group => group.attributes.hasAccessToAllBuilds ||
    linked.included?.some(other => other.type === "betaGroups" && other.id === group.id));
  availability.push("Internal groups with build access: " + enabled.length + " of " + internal.length);
  availability.push("Groups allowing iOS builds on Apple Silicon Macs: " +
    enabled.filter(g => g.attributes.iosBuildsAvailableForAppleSiliconMac).length);
  if (!enabled.length) return;
  await report("Internal tester status", async () => {
    const testers = new Map();
    let partial = false;
    for (const group of enabled) {
      const page = await get("betaGroups/" + group.id + "/betaTesters", {
        "fields[betaTesters]": "state,appDevices", limit: "200",
      });
      partial ||= !!page.links?.next;
      for (const row of page.data) testers.set(row.id, row.attributes);
    }
    const rows = [...testers.values()];
    const active = rows.filter(t => ["ACCEPTED", "INSTALLED"].includes(t.state)).length;
    const platforms = new Set(rows.flatMap(t => t.appDevices || [])
      .filter(d => d.appBuildVersion === build).map(d => d.platform));
    availability.push("Accepted or installed: " + active + " of " + rows.length +
      (partial ? " (first page)" : ""));
    availability.push("Platforms reported for this build by internal testers: " +
      ([...platforms].join(", ") || "none reported"));
  });
});
const summary = [
  "TestFlight " + (version || "") + " (" + current.attributes.version + ")",
  "Platform: " + (release?.platform || "unknown"),
  "Minimum OS: " + (current.attributes.minOsVersion || main?.attributes.minimumOsVersion || "unknown"),
  "Expired: " + (current.attributes.expired ?? "unknown"),
  "Processing: " + current.attributes.processingState,
  "Internal testing: " + (detail?.internalBuildState || "Not reported"),
  "External testing: " + (detail?.externalBuildState || "Not reported"),
  ...availability,
  "https://appstoreconnect.apple.com/apps/" + app.id + "/testflight/ios",
].join("\n\n");
console.log(summary);
if (env.GITHUB_STEP_SUMMARY) appendFileSync(env.GITHUB_STEP_SUMMARY, summary + "\n");
if (["FAILED", "INVALID"].includes(current.attributes.processingState)) process.exitCode = 1;
