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
  include: "buildBetaDetail,preReleaseVersion", sort: "-uploadedDate", limit: "1",
});
const current = builds.data[0];
if (!current) throw new Error("Build not visible yet. Retry after Apple finishes ingestion.");
const related = type => builds.included?.find(row => row.type === type)?.attributes;
const detail = related("buildBetaDetails");
const version = related("preReleaseVersions")?.version;
const summary = [
  "TestFlight " + (version || "") + " (" + current.attributes.version + ")",
  "Processing: " + current.attributes.processingState,
  "Internal testing: " + (detail?.internalBuildState || "Not reported"),
  "External testing: " + (detail?.externalBuildState || "Not reported"),
  "https://appstoreconnect.apple.com/apps/" + app.id + "/testflight/ios",
].join("\n\n");
console.log(summary);
if (env.GITHUB_STEP_SUMMARY) appendFileSync(env.GITHUB_STEP_SUMMARY, summary + "\n");
if (["FAILED", "INVALID"].includes(current.attributes.processingState)) process.exitCode = 1;
