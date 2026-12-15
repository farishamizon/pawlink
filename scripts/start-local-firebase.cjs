"use strict";

const assert = require("node:assert/strict");
const { spawnSync } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const args = process.argv.slice(2);
const [action, snapshot] = args;
assert(
  args.length === 0 ||
    (args.length === 1 && ["--check", "--export"].includes(action)) ||
    (args.length === 2 && action === "--import" && /^snapshot-\d{8}T\d{9}Z$/.test(snapshot)),
  "Use --check, --export, --import <snapshot-name>, or no arguments to start.",
);
assert.equal(process.platform, "win32", "Use this launcher on the Windows emulator host.");

const projectRoot = path.resolve(__dirname, "..");
const snapshotsRoot = path.join(projectRoot, ".firebase", "emulator-data", "demo-pawlink");
const functionsRoot = path.join(projectRoot, "functions");
const cliRoot = path.join(process.env.APPDATA, "npm", "node_modules", "firebase-tools");
const cliEntry = path.join(cliRoot, "lib", "bin", "firebase.js");
const cliPackage = JSON.parse(fs.readFileSync(path.join(cliRoot, "package.json"), "utf8"));
assert.equal(cliPackage.version, "15.33.0", "Review credential handling before switching CLI versions.");
assert(fs.existsSync(cliEntry), "Firebase CLI entry point is missing.");

function validateSnapshot(directory) {
  const metadata = JSON.parse(fs.readFileSync(path.join(directory, "firebase-export-metadata.json"), "utf8"));
  const components = {
    auth: "auth_export/accounts.json",
    firestore: "firestore_export/firestore_export.overall_export_metadata",
    storage: "storage_export/buckets.json",
  };
  for (const [service, file] of Object.entries(components)) {
    assert.equal(metadata[service]?.path, path.dirname(file), "Unexpected " + service + " export path.");
    assert(fs.statSync(path.join(directory, file)).isFile(), "Missing " + service + " export.");
  }
}

async function exportSnapshot() {
  const hubUrl = "http://127.0.0.1:4400";
  const locator = JSON.parse(fs.readFileSync(path.join(os.tmpdir(), "hub-demo-pawlink.json"), "utf8"));
  const response = await fetch(hubUrl, { redirect: "error", signal: AbortSignal.timeout(5000) });
  assert(response.ok, "Could not reach the local emulator hub.");
  const hub = await response.json();
  assert(locator.origins?.includes(hubUrl), "Missing demo-pawlink hub origin.");
  assert.equal(hub.pid, locator.pid, "Running hub does not match the demo-pawlink locator.");
  assert.equal(hub.version, cliPackage.version);
  assert.deepEqual(hub.origins, locator.origins);

  const timestamp = new Date().toISOString().replace(/[-:.]/g, "");
  const name = "snapshot-" + timestamp;
  const destination = path.join(snapshotsRoot, name);
  fs.mkdirSync(snapshotsRoot, { recursive: true });
  fs.mkdirSync(destination);
  const result = await fetch(hubUrl + "/_admin/export", {
    method: "POST",
    redirect: "error",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      path: destination,
      initiatedBy: "emulators:export",
      targets: ["auth", "firestore", "storage"],
    }),
    signal: AbortSignal.timeout(120000),
  });
  assert(result.ok, "Export failed. See the emulator logs.");
  validateSnapshot(destination);
  console.log("Restore with --import " + name);
}

if (action === "--export") {
  exportSnapshot().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
  return;
}

assert.equal(
  fs.readFileSync(path.join(functionsRoot, ".secret.local"), "utf8").trim(),
  "RESEND_API_KEY=pawlink-emulator-only-placeholder",
  "The local Resend secret must contain only the dummy value.",
);
for (const name of [".env", ".env.demo-pawlink", ".env.local", ".runtimeconfig.json"]) {
  assert(!fs.existsSync(path.join(functionsRoot, name)), `Review local Functions environment file ${name} before starting.`);
}

const isolatedRoot = fs.mkdtempSync(path.join(os.tmpdir(), "pawlink-firebase-"));
const env = {};
for (const name of ["PATH", "PATHEXT", "SYSTEMROOT", "WINDIR", "COMSPEC", "JAVA_HOME", "TEMP", "TMP"]) {
  if (process.env[name] !== undefined) env[name] = process.env[name];
}
Object.assign(env, {
  APPDATA: isolatedRoot,
  LOCALAPPDATA: isolatedRoot,
  USERPROFILE: isolatedRoot,
  XDG_CONFIG_HOME: isolatedRoot,
  CLOUDSDK_CONFIG: path.join(isolatedRoot, "gcloud"),
  GCE_METADATA_HOST: "127.0.0.1:1",
  FIREBASE_EMULATORS_PATH: process.env.FIREBASE_EMULATORS_PATH ??
    path.join(os.homedir(), ".cache", "firebase", "emulators"),
});

function run(nodeArgs) {
  const result = spawnSync(process.execPath, nodeArgs, {
    cwd: projectRoot,
    env,
    stdio: "inherit",
  });
  if (result.error) throw result.error;
  return result.status ?? 1;
}

try {
  const preflight = run([
    "-e",
    `const assert = require("node:assert/strict");
     const fs = require("node:fs");
     const path = require("node:path");
     const cliRoot = process.argv[1];
     const configstore = require(path.join(cliRoot, "lib", "configstore.js")).configstore;
     assert.equal(configstore.path, path.join(process.env.XDG_CONFIG_HOME, "configstore", "firebase-tools.json"));
     assert.equal(require(path.join(cliRoot, "lib", "auth.js")).getProjectDefaultAccount(process.cwd()), undefined);
     assert(!fs.existsSync(path.join(process.env.APPDATA, "gcloud", "application_default_credentials.json")));
     for (const name of ["GOOGLE_APPLICATION_CREDENTIALS", "FIREBASE_TOKEN", "FIREBASE_CONFIG", "GCLOUD_PROJECT", "GOOGLE_CLOUD_PROJECT"]) {
       assert.equal(process.env[name], undefined);
     }
     console.log("Firebase CLI 15.33.0 credential isolation preflight passed.");`,
    cliRoot,
  ]);
  process.exitCode = preflight;
  if (preflight === 0 && action !== "--check") {
    const importArgs = [];
    if (action === "--import") {
      const source = path.join(snapshotsRoot, snapshot);
      validateSnapshot(source);
      importArgs.push("--import", source);
    }
    process.exitCode = run([
      cliEntry, "emulators:start", "--project", "demo-pawlink",
      "--only", "auth,firestore,storage,functions", "--non-interactive", ...importArgs,
    ]);
  }
} finally {
  const relative = path.relative(os.tmpdir(), isolatedRoot);
  if (path.dirname(relative) === "." && relative.startsWith("pawlink-firebase-")) {
    fs.rmSync(isolatedRoot, { recursive: true, force: true });
  }
}
