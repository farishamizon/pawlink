"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { createRequire } = require("node:module");

const projectId = "demo-pawlink";
const hubUrl = "http://127.0.0.1:4400";
const password = "PawLink-demo-only-7357";
const owner = { uid: "post-screening-owner", email: "owner@pawlink.example.test", displayName: "Demo Owner" };
const administrator = { uid: "post-screening-admin", email: "admin@pawlink.example.test", displayName: "Demo Administrator" };

async function hubJson(route) {
  const response = await fetch(hubUrl + route, { redirect: "error", signal: AbortSignal.timeout(5000) });
  assert.equal(response.status, 200, "Emulator Hub request failed.");
  return response.json();
}

async function main() {
  const locator = JSON.parse(fs.readFileSync(path.join(os.tmpdir(), "hub-" + projectId + ".json"), "utf8"));
  const hub = await hubJson("/");
  assert(locator.origins?.includes(hubUrl), "Missing demo-pawlink hub origin.");
  assert.equal(hub.pid, locator.pid, "Running hub does not match the demo-pawlink locator.");
  assert.deepEqual(hub.origins, locator.origins);
  const emulators = await hubJson("/emulators");
  for (const [service, port] of Object.entries({ auth: 9099, firestore: 8080, functions: 5001, storage: 9199 })) {
    assert.equal(emulators[service]?.host, "127.0.0.1");
    assert.equal(emulators[service]?.port, port);
  }

  Object.assign(process.env, {
    FIREBASE_AUTH_EMULATOR_HOST: "127.0.0.1:9099",
    FIRESTORE_EMULATOR_HOST: "127.0.0.1:8080",
  });
  for (const variable of ["HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "GRPC_PROXY", "NO_PROXY", "NODE_USE_ENV_PROXY"]) {
    delete process.env[variable];
    delete process.env[variable.toLowerCase()];
  }
  const requireFunctions = createRequire(path.resolve(__dirname, "../functions/index.js"));
  const { initializeApp, deleteApp } = requireFunctions("firebase-admin/app");
  const { getAuth } = requireFunctions("firebase-admin/auth");
  const { getFirestore, FieldValue } = requireFunctions("firebase-admin/firestore");
  const app = initializeApp({ projectId });
  try {
    const auth = getAuth(app);
    const db = getFirestore(app);
    for (const user of [owner, administrator]) {
      const existing = await auth.getUser(user.uid).catch((error) => {
        if (error.code !== "auth/user-not-found") throw error;
        return null;
      });
      if (existing) assert.equal(existing.email, user.email, "Fixture UID belongs to a different account.");
      else await auth.createUser({ ...user, password, emailVerified: true });
    }
    const admin = await auth.getUser(administrator.uid);
    if (admin.customClaims?.admin !== true) {
      await auth.setCustomUserClaims(admin.uid, { ...admin.customClaims, admin: true });
    }

    const fixtures = [owner, administrator].map((user) => [
      "users/" + user.uid, { name: user.displayName, email: user.email },
    ]);
    const timestamp = FieldValue.serverTimestamp();
    for (const [mode, name] of [["normal", "Demo Clover"], ["lost", "Demo Juniper"]]) {
      const petId = "postscreeningfixture" + mode;
      const publicId = "postscreeningpublic" + mode;
      assert.match(petId, /^[A-Za-z0-9]{10,128}$/);
      assert.match(publicId, /^[A-Za-z0-9]{20,128}$/);
      const lostMode = mode === "lost";
      const profile = { name, species: "Cat", breed: "Domestic Shorthair", gender: "Female" };
      fixtures.push(
        ["pets/" + petId, { ...profile, ownerId: owner.uid, publicId, lostMode, createdAt: timestamp }],
        ["publicPetLinks/" + publicId, { petId }],
        ["publicPets/" + publicId, { ...profile, lostPetMode: lostMode }],
      );
      if (lostMode) {
        for (const status of ["pending", "reviewed"]) {
          fixtures.push(["foundPetReports/" + petId + "-" + status, {
            petId, publicId, ownerId: owner.uid, status,
            finderName: "Demo Finder", finderPhone: "2025550101",
            locationDescription: "Synthetic location near the park gate",
            latitude: null, longitude: null, message: "Synthetic sighting for local testing.",
            createdAt: timestamp, ...(status === "reviewed" ? { reviewedAt: timestamp } : {}),
          }]);
        }
      }
    }
    await db.runTransaction(async (transaction) => {
      const snapshots = await transaction.getAll(...fixtures.map(([name]) => db.doc(name)));
      snapshots.forEach((snapshot, index) => {
        if (!snapshot.exists) transaction.create(snapshot.ref, fixtures[index][1]);
      });
    });
    console.log("Synthetic PawLink fixtures are ready in demo-pawlink.");
  } finally {
    await deleteApp(app);
  }
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
