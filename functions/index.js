"use strict";

const crypto = require("node:crypto");

const { getApp, initializeApp } = require("firebase-admin/app");
const {
  getFirestore,
  Timestamp,
  FieldValue,
  FieldPath,
} = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const { getStorage } = require("firebase-admin/storage");

const { Resend } = require("resend");

const {
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const { defineSecret } = require("firebase-functions/params");
const logger = require("firebase-functions/logger");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { processDueReminderNotifications } = require("./reminder-notifications");
const { saveReminderSchedule } = require("./reminder-schedule");
const { onObjectFinalized } = require("firebase-functions/v2/storage");
const { getMessaging } = require("firebase-admin/messaging");
const {
  onDocumentCreated,
  onDocumentUpdated,
} = require("firebase-functions/v2/firestore");

// ==========================================
// FIREBASE INITIALIZATION
// ==========================================

const { qrTagEndpoints, retiredTagRef, publicPetFields, publicPetPhoto, writeQrTagAudit } = require("./qr-tag-lifecycle");

const { parseFoundPetReport, writeFoundPetReport } = require("./found-pet-report");

const emulatorProjectId = "demo-pawlink";
const isEmulator = process.env.FUNCTIONS_EMULATOR === "true";
const emulatorPorts = {
  FIREBASE_AUTH_EMULATOR_HOST: 9099,
  FIRESTORE_EMULATOR_HOST: 8080,
  FIREBASE_STORAGE_EMULATOR_HOST: 9199,
};

if (isEmulator) {
  const config = JSON.parse(process.env.FIREBASE_CONFIG || "{}");
  if (
    process.env.GCLOUD_PROJECT !== emulatorProjectId ||
    config?.projectId !== emulatorProjectId ||
    (process.env.GOOGLE_CLOUD_PROJECT !== undefined &&
      process.env.GOOGLE_CLOUD_PROJECT !== emulatorProjectId)
  ) {
    throw new Error("PawLink Functions emulator requires project demo-pawlink.");
  }

  for (const [name, port] of Object.entries(emulatorPorts)) {
    const endpoint = process.env[name];
    if (endpoint !== `127.0.0.1:${port}` && endpoint !== `[::1]:${port}`) {
      throw new Error(`PawLink Functions emulator requires loopback ${name} on port ${port}.`);
    }
  }

  // The underlying Cloud Storage client gives this variable precedence.
  const storageEndpoint = `http://${process.env.FIREBASE_STORAGE_EMULATOR_HOST}`;
  if (
    process.env.STORAGE_EMULATOR_HOST !== undefined &&
    process.env.STORAGE_EMULATOR_HOST !== storageEndpoint
  ) {
    throw new Error("PawLink Functions emulator has a conflicting Storage endpoint.");
  }
  process.env.STORAGE_EMULATOR_HOST = storageEndpoint;
  initializeApp({
    projectId: emulatorProjectId,
    storageBucket: `${emulatorProjectId}.appspot.com`,
  });
} else {
  if (
    (process.env.FUNCTIONS_EMULATOR !== undefined &&
      process.env.FUNCTIONS_EMULATOR !== "false") ||
    process.env.GCLOUD_PROJECT === emulatorProjectId ||
    process.env.GOOGLE_CLOUD_PROJECT === emulatorProjectId ||
    process.env.FIREBASE_DEBUG_MODE === "true" ||
    [...Object.keys(emulatorPorts), "STORAGE_EMULATOR_HOST"].some(
      (name) => process.env[name] !== undefined
    )
  ) {
    throw new Error("PawLink detected local configuration without FUNCTIONS_EMULATOR=true.");
  }
  initializeApp();
}

const db = getFirestore();
const storage = getStorage();
const resendApiKey = defineSecret("RESEND_API_KEY");

// ==========================================
// CONFIGURATION
// ==========================================

const REGION = "asia-southeast1";

const adminOptions = {
  region: REGION,
  enforceAppCheck: !isEmulator,
  maxInstances: 2,
  timeoutSeconds: 20,
};

async function requireAdministrator(request) {
  const uid = requireAuth(request);
  if (request.auth.token.admin !== true) {
    throw new HttpsError("permission-denied", "Administrator access required.");
  }
  const account = await getAuth().getUser(uid).catch((error) => {
    if (error.code !== "auth/user-not-found") throw error;
    return null;
  });
  if (!account || account.disabled || account.customClaims?.admin !== true) {
    throw new HttpsError("permission-denied", "Administrator access required.");
  }
}

function adminText(value) {
  return typeof value === "string" ? value.slice(0, 250) : "";
}

function adminDate(value) {
  return value instanceof Timestamp ? value.toDate().toISOString() : null;
}

function adminPet(doc) {
  return {
    id: doc.id,
    name: adminText(doc.get("name")),
    species: adminText(doc.get("species")),
    breed: adminText(doc.get("breed")),
    lostMode: doc.get("lostMode") === true,
  };
}

exports.adminOverview = onCall(adminOptions, async (request) => {
  await requireAdministrator(request);
  const pets = db.collection("pets");
  const [users, registeredPets, lostPets, securityEvents] = await Promise.all([
    db.collection("users").count().get(),
    pets.count().get(),
    pets.where("lostMode", "==", true).count().get(),
    db.collection("lostPetActivityLogs").count().get(),
  ]);
  return {
    userProfiles: users.data().count,
    pets: registeredPets.data().count,
    lostPets: lostPets.data().count,
    securityEvents: securityEvents.data().count,
  };
});

exports.adminListRecords = onCall(adminOptions, async (request) => {
  await requireAdministrator(request);
  const { section, cursor } = request.data ?? {};
  if (cursor != null && (typeof cursor !== "string" || cursor.length === 0 ||
      Buffer.byteLength(cursor) > (section === "users" ? 4096 : 1500) ||
      (section !== "users" && (cursor.includes("/") || cursor === "." || cursor === "..")))) {
    throw new HttpsError("invalid-argument", "Invalid page cursor.");
  }

  const pageSize = 20;
  if (section === "users") {
    const page = await getAuth().listUsers(pageSize, cursor ?? undefined).catch((error) => {
      if (error.code === "auth/invalid-page-token") {
        throw new HttpsError("invalid-argument", "Invalid page cursor.");
      }
      throw error;
    });
    return {
      rows: page.users.map((user) => ({
        id: user.uid,
        name: adminText(user.displayName),
        createdAt: new Date(user.metadata.creationTime).toISOString(),
      })),
      nextCursor: page.pageToken ?? null,
    };
  }

  let records;
  let format;
  switch (section) {
    case "pets":
      records = db.collection("pets");
      format = adminPet;
      break;
    case "lostPets":
      records = db.collection("pets").where("lostMode", "==", true);
      format = adminPet;
      break;
    case "securityLogs":
      records = db.collection("lostPetActivityLogs").orderBy("createdAt", "desc");
      format = (doc) => ({
        id: doc.id,
        action: ["LOST_MODE_ACTIVATED", "LOST_MODE_DEACTIVATED", "PET_DELETED",
          "QR_TAG_REPLACED", "QR_TAG_REVOKED", "QR_TAG_ISSUED"]
          .includes(doc.get("action")) ? doc.get("action") : "OTHER",
        petId: adminText(doc.get("petId")),
        createdAt: adminDate(doc.get("createdAt")),
      });
      break;
    default:
      throw new HttpsError("invalid-argument", "Unknown dashboard section.");
  }

  if (section === "securityLogs") {
    records = records.orderBy(FieldPath.documentId(), "desc");
    if (cursor != null) {
      const last = await db.collection("lostPetActivityLogs").doc(cursor).get();
      if (!last.exists || !(last.get("createdAt") instanceof Timestamp)) {
        throw new HttpsError("invalid-argument", "Page expired. Reload this section.");
      }
      records = records.startAfter(last);
    }
  } else {
    records = records.orderBy(FieldPath.documentId());
    if (cursor != null) records = records.startAfter(cursor);
  }
  const page = await records.limit(pageSize + 1).get();
  const docs = page.docs.slice(0, pageSize);
  return {
    rows: docs.map(format),
    nextCursor: page.size > pageSize ? docs.at(-1).id : null,
  };
});

const OTP_EXPIRY_MS = 5 * 60 * 1000;
const OTP_COOLDOWN_MS = 60 * 1000;
const RATE_WINDOW_MS = 60 * 60 * 1000;

const MAX_OTP_ATTEMPTS = 5;
const MAX_REQUESTS_PER_HOUR = 5;
const MAX_FAILURES_PER_HOUR = 10;

const functionOptions = {
  region: REGION,
  secrets: [resendApiKey],
  maxInstances: 3,
  concurrency: 10,
  timeoutSeconds: 30,
};

// ==========================================
// HELPERS
// ==========================================

function requireAuth(request) {
  const uid = request.auth?.uid;

  if (!uid) {
    throw new HttpsError(
      "unauthenticated",
      "Please sign in first."
    );
  }

  return uid;
}

function requirePetId(data) {
  const petId = data?.petId;

  if (
    typeof petId !== "string" ||
    !/^[A-Za-z0-9-]{10,128}$/.test(petId)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "A valid pet ID is required."
    );
  }

  return petId;
}

function requireOTP(data) {
  const code = data?.code;

  if (
    typeof code !== "string" ||
    !/^\d{6}$/.test(code)
  ) {
    throw new HttpsError(
      "invalid-argument",
      "Please enter a six-digit OTP."
    );
  }

  return code;
}

function generateOTP() {
  return crypto.randomInt(0, 1000000)
    .toString()
    .padStart(6, "0");
}

function hashOTP(uid, petId, code) {
  return crypto
    .createHmac("sha256", resendApiKey.value())
    .update(`${uid}:${petId}:${code}`)
    .digest("hex");
}

function verifyHash(expected, actual) {
  if (
    typeof expected !== "string" ||
    !/^[a-f0-9]{64}$/.test(expected)
  ) {
    return false;
  }

  return crypto.timingSafeEqual(
    Buffer.from(expected, "hex"),
    Buffer.from(actual, "hex")
  );
}

function millis(value) {
  return value?.toMillis?.() || 0;
}

function timestamp(value) {
  return Timestamp.fromMillis(value);
}

function petReference(petId) {
  return db.collection("pets").doc(petId);
}

function challengeReference(uid, petId) {
  return db
    .collection("lostPetOtpChallenges")
    .doc(`${uid}_${petId}`);
}

function rateReference(uid) {
  return db
    .collection("lostPetOtpRateLimits")
    .doc(uid);
}

function validateOwnedPet(snapshot, uid) {
  if (
    !snapshot.exists ||
    snapshot.get("ownerId") !== uid
  ) {
    throw new HttpsError(
      "permission-denied",
      "Pet not found or access denied."
    );
  }

  if (snapshot.get("deletionStatus") === "deleting") {
  throw new HttpsError(
    "failed-precondition",
    "This pet is currently being deleted."
  );
}

}

function validateOwnership(snapshot, uid) {
  validateOwnedPet(snapshot, uid);
  const publicId = snapshot.get("publicId");

  if (
    typeof publicId !== "string" ||
    !/^[A-Za-z0-9]{20,128}$/.test(publicId)
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Generate the pet QR profile first."
    );
  }

  return publicId;
}

// Verify that the public QR identity belongs to this pet.
async function validatePublicMapping(tx, petId, publicId) {
  const linkRef = db
    .collection("publicPetLinks")
    .doc(publicId);

  const linkSnap = await tx.get(linkRef);

  if (
    !linkSnap.exists ||
    linkSnap.get("petId") !== petId
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Invalid public QR mapping."
    );
  }
}

function currentRateWindow(data, now) {
  const previousStart = millis(data?.windowStart);

  const active =
    previousStart > 0 &&
    now - previousStart < RATE_WINDOW_MS;

  return {
    windowStart: active ? previousStart : now,
    requestCount: active
      ? (data?.requestCount || 0)
      : 0,
    failureCount: active
      ? (data?.failureCount || 0)
      : 0,
  };
}

// ==========================================
// DELETE PET CLEANUP HELPERS
// ==========================================

// Delete documents in small batches.
// Can be called again safely if interrupted.
async function deleteQueryDocuments(query) {
  let deletedCount = 0;

  while (true) {
    const snapshot = await query.limit(100).get();

    if (snapshot.empty) {
      break;
    }

    const batch = db.batch();

    for (const doc of snapshot.docs) {
      batch.delete(doc.ref);
    }

    await batch.commit();
    deletedCount += snapshot.size;
  }

  return deletedCount;
}

// ==========================================
// FUNCTION 1: REQUEST LOST PET OTP
// ==========================================

exports.requestLostPetOTP = onCall(
  functionOptions,
  async (request) => {
    const uid = requireAuth(request);
    const petId = requirePetId(request.data);

    // Email must come from Firebase Auth.
    const user = await getAuth().getUser(uid);

    if (
      user.disabled ||
      !user.email ||
      !user.emailVerified
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Please verify your PawLink account email."
      );
    }

    const petRef = petReference(petId);
    const challengeRef = challengeReference(uid, petId);
    const rateRef = rateReference(uid);

    const code = generateOTP();
    const otpHash = hashOTP(uid, petId, code);
    const requestId = crypto.randomUUID();

    // --------------------------------------
    // RESERVE OTP ATOMICALLY
    // --------------------------------------

    await db.runTransaction(async (tx) => {
      const [
        petSnap,
        challengeSnap,
        rateSnap,
      ] = await Promise.all([
        tx.get(petRef),
        tx.get(challengeRef),
        tx.get(rateRef),
      ]);

      const publicId = validateOwnership(petSnap, uid);

await validatePublicMapping(tx, petId, publicId);

const publicSnap = await tx.get(
  db.collection("publicPets").doc(publicId)
);

if (!publicSnap.exists) {
  throw new HttpsError(
    "failed-precondition",
    "Public QR profile not found."
  );
}

      if (petSnap.get("lostMode") === true) {
        throw new HttpsError(
          "failed-precondition",
          "Lost Pet Mode is already active."
        );
      }

      const now = Date.now();

      const previous = challengeSnap.data() || {};

      const lastRequested = millis(
        previous.lastRequestedAt
      );

      if (
        lastRequested > 0 &&
        now - lastRequested < OTP_COOLDOWN_MS
      ) {
        throw new HttpsError(
          "resource-exhausted",
          "Please wait 60 seconds before requesting another code."
        );
      }

      const rate = currentRateWindow(
        rateSnap.data(),
        now
      );

      if (
        rate.requestCount >= MAX_REQUESTS_PER_HOUR ||
        rate.failureCount >= MAX_FAILURES_PER_HOUR
      ) {
        throw new HttpsError(
          "resource-exhausted",
          "OTP limit reached. Please try again later."
        );
      }

      // Writes begin after all reads.

      tx.set(rateRef, {
        uid,
        windowStart: timestamp(rate.windowStart),
        requestCount: rate.requestCount + 1,
        failureCount: rate.failureCount,
      }, { merge: true });

      tx.set(challengeRef, {
        uid,
        petId,
        requestId,
        publicId,
        otpHash,
        attempts: 0,
        deliveryStatus: "pending",
        createdAt: timestamp(now),
        lastRequestedAt: timestamp(now),
        expiresAt: timestamp(now + OTP_EXPIRY_MS),
      });
    });

    // --------------------------------------
    // SEND EMAIL OUTSIDE TRANSACTION
    // --------------------------------------

    let emailAccepted = false;

    if (isEmulator) {
      emailAccepted = true;
    } else {
      try {
        const resend = new Resend(resendApiKey.value());
        const response = await resend.emails.send({
          from: "PawLink Security <security@mypawlink.xyz>",
          to: [user.email],
          subject: "PawLink Lost Pet Mode OTP",
          text:
            `Your PawLink verification code is ${code}.\n\n` +
            "This code expires in 5 minutes.\n\n" +
            "Do not share this code with anyone.\n\n" +
            "If you did not request this code, ignore this email.",
        });

        emailAccepted = !response.error && Boolean(response.data?.id);
        if (!emailAccepted) {
          logger.error("Resend rejected OTP email", { uid, petId, requestId });
        }
      } catch {
        logger.error("OTP email delivery request failed", { uid, petId, requestId });
      }
    }

    // --------------------------------------
    // UPDATE DELIVERY STATUS SAFELY
    // --------------------------------------

    let currentRequest = false;

    await db.runTransaction(async (tx) => {
      const snap = await tx.get(challengeRef);

      if (
        !snap.exists ||
        snap.get("requestId") !== requestId
      ) {
        return;
      }

      currentRequest = true;

      if (emailAccepted) {
        tx.update(challengeRef, {
          deliveryStatus: "sent",
        });
      } else {
        tx.update(challengeRef, {
          deliveryStatus: "failed",
          otpHash: FieldValue.delete(),
        });
      }
    });

    if (!emailAccepted || !currentRequest) {
      throw new HttpsError(
        "unavailable",
        "Unable to complete OTP request. Please try again later."
      );
    }

    if (isEmulator) {
      logger.info("Simulated Lost Pet OTP email", { requestId, code });
    }

    return {
      success: true,
      expiresInSeconds: 300,
      message: "Verification code requested.",
    };
  }
);

// ==========================================
// FUNCTION 2: VERIFY LOST PET OTP
// ==========================================

exports.verifyLostPetOTP = onCall(
  functionOptions,
  async (request) => {
    const uid = requireAuth(request);
    const petId = requirePetId(request.data);
    const code = requireOTP(request.data);

    const petRef = petReference(petId);
    const challengeRef = challengeReference(uid, petId);
    const rateRef = rateReference(uid);

    const submittedHash = hashOTP(uid, petId, code);

    const result = await db.runTransaction(async (tx) => {
      // ------------------------------------
      // READ PRIVATE PET AND OTP DATA
      // ------------------------------------

      const [
        petSnap,
        challengeSnap,
        rateSnap,
      ] = await Promise.all([
        tx.get(petRef),
        tx.get(challengeRef),
        tx.get(rateRef),
      ]);

      const publicId = validateOwnership(
        petSnap,
        uid
      );

      await validatePublicMapping(tx, petId, publicId);

      // ------------------------------------
      // READ PUBLIC PET BEFORE WRITES
      // ------------------------------------

      const publicRef = db
        .collection("publicPets")
        .doc(publicId);

      const publicSnap = await tx.get(publicRef);

      // All Firestore reads are now complete.

      if (petSnap.get("lostMode") === true) {
        return "already-active";
      }

      if (!publicSnap.exists) {
        return "missing-public-profile";
      }

      const challenge = challengeSnap.data();

      if (
        !challenge ||
        challenge.uid !== uid ||
        challenge.petId !== petId ||
        (challenge.publicId !== publicId &&
          (challenge.publicId !== undefined || (petSnap.get("qrTagVersion") ?? 0) > 0)) ||
        challenge.deliveryStatus !== "sent" ||
        !challenge.otpHash
      ) {
        return "missing";
      }

      const now = Date.now();

      const rate = currentRateWindow(
        rateSnap.data(),
        now
      );

      if (rate.failureCount >= MAX_FAILURES_PER_HOUR) {
        return "locked";
      }

      if (millis(challenge.expiresAt) <= now) {
        return "expired";
      }

      if (challenge.attempts >= MAX_OTP_ATTEMPTS) {
        return "locked";
      }

      // ------------------------------------
      // VERIFY OTP
      // ------------------------------------

      const correct = verifyHash(
        challenge.otpHash,
        submittedHash
      );

      if (!correct) {
        const nextAttempts = challenge.attempts + 1;
        const nextFailures = rate.failureCount + 1;

        // Count failed attempts atomically.
        tx.update(challengeRef, {
          attempts: nextAttempts,
        });

        tx.set(rateRef, {
          uid,
          windowStart: timestamp(rate.windowStart),
          requestCount: rate.requestCount,
          failureCount: nextFailures,
        }, { merge: true });

        if (
          nextAttempts >= MAX_OTP_ATTEMPTS ||
          nextFailures >= MAX_FAILURES_PER_HOUR
        ) {
          return "locked";
        }

        return "incorrect";
      }

      // ------------------------------------
      // ACTIVATE LOST PET MODE
      // ------------------------------------

      tx.update(petRef, {
        lostMode: true,
      });

      tx.update(publicRef, {
        lostPetMode: true,
      });

      // OTP is single-use.
      tx.delete(challengeRef);

      // ------------------------------------
      // ACTIVITY LOG
      // ------------------------------------

      const auditRef = db
        .collection("lostPetActivityLogs")
        .doc();

      tx.create(auditRef, {
  ownerId: uid,
  petId,
  publicId,
  action: "LOST_MODE_ACTIVATED",
  createdAt: FieldValue.serverTimestamp(),
});

// ------------------------------------
// SECURITY NOTIFICATION
// ------------------------------------

const notificationRef = db
  .collection("notifications")
  .doc(`security_${auditRef.id}`);

const petName =
  petSnap.get("name") ||
  petSnap.get("petName") ||
  "Your pet";

tx.create(notificationRef, {
  userId: uid,
  petId,
  auditLogId: auditRef.id,
  type: "Security",
  action: "LOST_MODE_ACTIVATED",
  title: "Lost Pet Mode Activated",
  message:
    `Lost Pet Mode has been activated for ${petName}. ` +
    "Your permitted contact details may now be visible to public finders.",
  isRead: false,
  createdAt: FieldValue.serverTimestamp(),
});

return "activated";
    });

    // ======================================
    // HANDLE RESULTS
    // ======================================

    switch (result) {
      case "activated":
        return {
          success: true,
          lostPetMode: true,
          message: "Lost Pet Mode activated successfully.",
        };

      case "incorrect":
        throw new HttpsError(
          "permission-denied",
          "Incorrect verification code."
        );

      case "locked":
        throw new HttpsError(
          "resource-exhausted",
          "Too many incorrect attempts. Please try again later."
        );

      case "expired":
        throw new HttpsError(
          "deadline-exceeded",
          "OTP expired. Please request a new code."
        );

      case "already-active":
        throw new HttpsError(
          "failed-precondition",
          "Lost Pet Mode is already active."
        );

      case "missing-public-profile":
        throw new HttpsError(
          "failed-precondition",
          "Public QR profile not found."
        );

      default:
        throw new HttpsError(
          "failed-precondition",
          "No valid OTP found. Please request a new code."
        );
    }
  }
);

// ==========================================
// FUNCTION 3: GET LOST PET OWNER CONTACT
// ==========================================

exports.getLostPetContact = onCall(
  {
    region: REGION,
    maxInstances: 3,
    concurrency: 10,
    timeoutSeconds: 15,
  },
  async (request) => {
    const publicId = request.data?.publicId;

    // Validate the public QR identifier.
    if (
      typeof publicId !== "string" ||
      !/^[A-Za-z0-9]{20,128}$/.test(publicId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "A valid public pet ID is required."
      );
    }

    const publicRef = db.collection("publicPets").doc(publicId);
    const linkRef = db.collection("publicPetLinks").doc(publicId);

    return db.runTransaction(async (tx) => {
      // Check the public pet and its private mapping.
      const [publicSnap, linkSnap] = await tx.getAll(publicRef, linkRef);

      if (!publicSnap.exists || !linkSnap.exists) {
        throw new HttpsError(
          "not-found",
          "Pet profile not found."
        );
      }

      // Never disclose contact in Normal Mode.
      if (publicSnap.get("lostPetMode") !== true) {
        return {
          available: false,
          message: "Owner contact is private.",
        };
      }

      const petId = linkSnap.get("petId");

      if (
        typeof petId !== "string" ||
        !/^[A-Za-z0-9-]{10,128}$/.test(petId)
      ) {
        throw new HttpsError(
          "not-found",
          "Pet profile not found."
        );
      }

      const petSnap = await tx.get(db.collection("pets").doc(petId));


  if (
    !petSnap.exists ||
    petSnap.get("publicId") !== publicId ||
    petSnap.get("lostMode") !== true ||
    petSnap.get("deletionStatus") === "deleting"
  ) {
    return {
      available: false,
      message: "Owner contact is unavailable.",
    };
  }


      const ownerId = petSnap.get("ownerId");

      if (typeof ownerId !== "string" || !ownerId) {
        throw new HttpsError(
          "failed-precondition",
          "Pet owner information is unavailable."
        );
      }

      const userSnap = await tx.get(db.collection("users").doc(ownerId));
      const profile = userSnap.data() || {};

      const allowPhone = profile.allowPhoneDisclosure === true;
      const allowEmail = profile.allowEmailDisclosure === true;

      let phoneNumber = null;
      let emailAddress = null;

      if (
        allowPhone &&
        typeof profile.phoneNumber === "string" &&
        /^\+?[0-9]{9,15}$/.test(profile.phoneNumber)
      ) {
        phoneNumber = profile.phoneNumber;
      }

      if (allowEmail) {
        const ownerAuth = await getAuth().getUser(ownerId);

        if (
          !ownerAuth.disabled &&
          ownerAuth.emailVerified &&
          ownerAuth.email
        ) {
          emailAddress = ownerAuth.email;
        }
      }

      // Do not return private profile fields.
      return {
        available: phoneNumber !== null || emailAddress !== null,
        phoneNumber,
        emailAddress,
      };
    });
  }
);

// ==========================================
// FUNCTION 4: DEACTIVATE LOST PET MODE
// ==========================================

exports.deactivateLostPetMode = onCall(
  {
    region: REGION,
    maxInstances: 3,
    concurrency: 10,
    timeoutSeconds: 30,
  },
  async (request) => {
    // Only authenticated owners can deactivate.
    const uid = requireAuth(request);
    const petId = requirePetId(request.data);

    const petRef = db.collection("pets").doc(petId);

    const result = await db.runTransaction(async (tx) => {
      // Read private pet data.
      const petSnap = await tx.get(petRef);

      validateOwnedPet(petSnap, uid);
      const revoked = !petSnap.get("publicId") && (petSnap.get("qrTagVersion") ?? 0) > 0;
      const publicId = revoked ? null : validateOwnership(petSnap, uid);
      const publicRef = publicId === null ? null : db.collection("publicPets").doc(publicId);
      if (publicRef) {
        await validatePublicMapping(tx, petId, publicId);
        if (!(await tx.get(publicRef)).exists) {
          throw new HttpsError("failed-precondition", "Public pet profile not found.");
        }
      }

      // Already deactivated.
      if (petSnap.get("lostMode") !== true) {
        return {
          success: true,
          alreadyInactive: true,
        };
      }

      // Update both documents atomically.
      tx.update(petRef, {
        lostMode: false,
      });

      if (publicRef) tx.update(publicRef, { lostPetMode: false });

      // Record activity.
      const auditRef = db
        .collection("lostPetActivityLogs")
        .doc();

      tx.create(auditRef, {
  ownerId: uid,
  petId,
  publicId,
  action: "LOST_MODE_DEACTIVATED",
  createdAt: FieldValue.serverTimestamp(),
});

// ------------------------------------
// SECURITY NOTIFICATION
// ------------------------------------

const notificationRef = db
  .collection("notifications")
  .doc(`security_${auditRef.id}`);

const petName =
  petSnap.get("name") ||
  petSnap.get("petName") ||
  "Your pet";

tx.create(notificationRef, {
  userId: uid,
  petId,
  auditLogId: auditRef.id,
  type: "Security",
  action: "LOST_MODE_DEACTIVATED",
  title: "Lost Pet Mode Deactivated",
  message:
    `Lost Pet Mode has been deactivated for ${petName}. ` +
    "Your contact information is now hidden from public finders in Normal Mode.",
  isRead: false,
  createdAt: FieldValue.serverTimestamp(),
});

return {
  success: true,
  lostPetMode: false,
};
    });

    return result;
  }
);

// ==========================================
// FUNCTION 5: SUBMIT FOUND PET REPORT
// ==========================================



exports.submitFoundPetReport = onCall(
  {
    region: REGION,
    maxInstances: 3,
    concurrency: 10,
    timeoutSeconds: 30,
    enforceAppCheck: !isEmulator,
  },
  async (request) => {
    const report = parseFoundPetReport(request.data || {});
    const { publicId } = report;

    // ------------------------------------------
    // 4. Get public pet mapping
    // ------------------------------------------

    const publicRef = db
      .collection("publicPets")
      .doc(publicId);

    const linkRef = db
      .collection("publicPetLinks")
      .doc(publicId);

    const linkSnap = await linkRef.get();

    if (!linkSnap.exists) {
      throw new HttpsError(
        "not-found",
        "Pet profile not found."
      );
    }

    const petId = linkSnap.get("petId");

    if (
      typeof petId !== "string" ||
      !/^[A-Za-z0-9-]{10,128}$/.test(petId)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Invalid pet mapping."
      );
    }

    const petRef = db.collection("pets").doc(petId);

    // ------------------------------------------
    // 5. Rate limiting
    // ------------------------------------------
    // Maximum 3 reports per pet within a 30-minute window,
    // per App Check token in production and per local pet in the emulator.
    //
    // This is a basic abuse-control mechanism,
    // not a guaranteed per-person limit.

    let rateBucket = "local-emulator";
    if (!isEmulator) {
      const token = request.rawRequest.headers["x-firebase-appcheck"];

      if (typeof token !== "string" || !token) {
        throw new HttpsError(
          "failed-precondition",
          "App verification is required."
        );
      }

      rateBucket = crypto.createHash("sha256").update(token).digest("hex");
    }

    const rateRef = db
      .collection("foundPetReportRateLimits")
      .doc(`${publicId}_${rateBucket}`);

    const reportRef = db
      .collection("foundPetReports")
      .doc();

    const now = Date.now();
    const windowMs = 30 * 60 * 1000;
    const maxReports = 3;

    // ------------------------------------------
    // 6. Firestore transaction
    // ------------------------------------------

    const result = await db.runTransaction(async (tx) => {
      const [publicSnap, petSnap, rateSnap, currentLink] =
        await Promise.all([
          tx.get(publicRef),
          tx.get(petRef),
          tx.get(rateRef),
          tx.get(linkRef),
        ]);

      if (!publicSnap.exists || !petSnap.exists || currentLink.get("petId") !== petId) {
        throw new HttpsError(
          "not-found",
          "Pet profile not found."
        );
      }
      // ==========================================
// DELETE PET PROTECTION
// ==========================================

// Prevent new finder reports while the
// pet is being deleted.
if (petSnap.get("deletionStatus") === "deleting") {
  throw new HttpsError(
    "failed-precondition",
    "This pet profile is no longer available."
  );
}

      const ownerId = petSnap.get("ownerId");

      if (
        typeof ownerId !== "string" ||
        !ownerId
      ) {
        throw new HttpsError(
          "failed-precondition",
          "Pet owner not found."
        );
      }

      // Verify Lost Pet Mode is still active.
      if (
        petSnap.get("publicId") !== publicId ||
        petSnap.get("lostMode") !== true ||
        publicSnap.get("lostPetMode") !== true
      ) {
        throw new HttpsError(
          "failed-precondition",
          "This pet is not currently reported missing."
        );
      }

      // Check report limit.
      let count = 0;
      let windowStart = now;

      if (rateSnap.exists) {
        const savedStart = rateSnap.get("windowStart");
        const savedCount = rateSnap.get("count");

        if (
          typeof savedStart === "number" &&
          now - savedStart < windowMs
        ) {
          windowStart = savedStart;
          count = typeof savedCount === "number"
            ? savedCount
            : 0;
        }
      }

      if (count >= maxReports) {
        throw new HttpsError(
          "resource-exhausted",
          "Too many reports. Please try again later."
        );
      }

      // Update rate-limit counter.
      tx.set(rateRef, {
        publicId,
        count: count + 1,
        windowStart,
        updatedAt: FieldValue.serverTimestamp(),
      });

      writeFoundPetReport(tx, reportRef, report, petId, ownerId, petSnap);

      return {
        success: true,
        reportId: reportRef.id,
        message: "Found pet report submitted successfully.",
      };
    });

    return result;
  }
);

// Photo endpoints only exist on the isolated emulator runtime.
if (isEmulator) {
  Object.assign(exports, require("./found-pet-photos").photoEndpoints({
    db, auth: getAuth(), bucket: storage.bucket(), parseFoundPetReport, writeFoundPetReport,
  }));
}

const stageMedia = process.env.PAWLINK_STAGING_MEDIA_CANDIDATE === "true";
const productionMedia = process.env.PAWLINK_PRODUCTION_MEDIA_CANDIDATE === "true";
if (stageMedia || productionMedia) {
  const { mediaConfig, stage, production } = require("./staging-media/config");
  const project = stageMedia ? stage : production;
  if (isEmulator || (stageMedia && productionMedia) || getApp().options.projectId !== project) {
    throw new Error("Media candidate does not match its Firebase project.");
  }
  const config = mediaConfig(project);
  Object.assign(exports, require("./staging-media/endpoints").mediaEndpoints({
    db, config, credential: getApp().options.credential,
    auth: getAuth(), appCheck: require("firebase-admin/app-check").getAppCheck(),
    rawBucket: storage.bucket(config.rawBucket),
    approvedBucket: storage.bucket(config.approvedBucket),
    parseFoundPetReport, writeFoundPetReport,
  }));
}

// ==========================================
// FUNCTION 6: MARK FOUND PET REPORT REVIEWED
// ==========================================

exports.markFoundPetReportReviewed = onCall(
  {
    region: REGION,
    maxInstances: 3,
    concurrency: 10,
    timeoutSeconds: 20,
  },
  async (request) => {

    // ------------------------------------------
    // 1. Require authenticated owner
    // ------------------------------------------

    const uid = requireAuth(request);

    const reportId = request.data?.reportId;

    // ------------------------------------------
    // 2. Validate report ID
    // ------------------------------------------

    if (
      typeof reportId !== "string" ||
      !/^[A-Za-z0-9]{10,128}$/.test(reportId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "A valid report ID is required."
      );
    }

    const reportRef = db
      .collection("foundPetReports")
      .doc(reportId);

    // ------------------------------------------
    // 3. Verify ownership and update status
    // ------------------------------------------


const result = await db.runTransaction(async (tx) => {
  const reportSnap = await tx.get(reportRef);

  if (!reportSnap.exists) {
    throw new HttpsError(
      "not-found",
      "Report not found."
    );
  }

  if (reportSnap.get("ownerId") !== uid) {
    throw new HttpsError(
      "permission-denied",
      "You do not have permission to update this report."
    );
  }

  const petId = reportSnap.get("petId");

  if (
    typeof petId !== "string" ||
    !/^[A-Za-z0-9-]{10,128}$/.test(petId)
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Invalid pet reference."
    );
  }

  const petSnap = await tx.get(petReference(petId));

  if (
    !petSnap.exists ||
    petSnap.get("ownerId") !== uid ||
    petSnap.get("deletionStatus") === "deleting"
  ) {
    throw new HttpsError(
      "failed-precondition",
      "This pet is no longer available."
    );
  }

  const currentStatus = reportSnap.get("status");

  if (currentStatus === "reviewed") {
    return {
      success: true,
      status: "reviewed",
      alreadyReviewed: true,
    };
  }

  if (currentStatus !== "pending") {
    throw new HttpsError(
      "failed-precondition",
      "This report cannot be marked as reviewed."
    );
  }

  tx.update(reportRef, {
    status: "reviewed",
    reviewedAt: FieldValue.serverTimestamp(),
    reviewedBy: uid,
  });

  return {
    success: true,
    status: "reviewed",
    alreadyReviewed: false,
  };
});


    return result;
  }
);



 // ==========================================
 // FUNCTION 7: DELETE PET
 // RETRY-SAFE CLEANUP
 // ==========================================


exports.deletePet = onCall(
  {
    region: REGION,
    maxInstances: 1,
    concurrency: 1,
    timeoutSeconds: 540,
  },
  async (request) => {
    const uid = requireAuth(request);
    const petId = requirePetId(request.data);
    const petRef = petReference(petId);
    const deletionToken = crypto.randomUUID();
    const leaseDurationMs = 12 * 60 * 1000;

    // 1. VERIFY OWNER AND ACQUIRE DELETION LOCK
    const { publicId } = await db.runTransaction(async (tx) => {
      const snap = await tx.get(petRef);

      if (!snap.exists || snap.get("ownerId") !== uid) {
        throw new HttpsError(
          "permission-denied",
          "Pet not found or access denied."
        );
      }

      const status = snap.get("deletionStatus");

      if (status && status !== "deleting") {
        throw new HttpsError(
          "failed-precondition",
          "Invalid deletion state."
        );
      }

      const now = Date.now();
      const expiresAt = millis(
        snap.get("deletionLeaseUntil")
      );

      if (status === "deleting" && expiresAt > now) {
        throw new HttpsError(
          "failed-precondition",
          "Pet deletion is processing. Try again after 12 minutes."
        );
      }

      const publicId = snap.get("publicId") || null;

      if (
        publicId !== null &&
        (
          typeof publicId !== "string" ||
          !/^[A-Za-z0-9]{20,128}$/.test(publicId)
        )
      ) {
        throw new HttpsError(
          "failed-precondition",
          "Invalid public QR identifier."
        );
      }

      // Verify public QR mapping before acquiring deletion lock.
if (publicId !== null) {
  const linkRef = db
    .collection("publicPetLinks")
    .doc(publicId);

  const publicRef = db
    .collection("publicPets")
    .doc(publicId);

  const [linkSnap, publicSnap] = await Promise.all([
    tx.get(linkRef),
    tx.get(publicRef),
  ]);

  if (
    linkSnap.exists &&
    linkSnap.get("petId") !== petId
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Public QR identity conflict."
    );
  }

  if (publicSnap.exists && !linkSnap.exists) {
    throw new HttpsError(
      "failed-precondition",
      "Public QR mapping requires administrator review."
    );
  }
}
      tx.update(petRef, {
        deletionStatus: "deleting",
        deletionToken,
        deletionLeaseUntil: Timestamp.fromMillis(
          now + leaseDurationMs
        ),
        ...(status !== "deleting"
          ? {
              deletionStartedAt:
                FieldValue.serverTimestamp(),
            }
          : {}),
      });

      return { publicId };
    });

    try {
      // 2. DISABLE PUBLIC QR ACCESS
if (publicId) {
  await db.runTransaction(async (tx) => {
    const linkRef = db
      .collection("publicPetLinks")
      .doc(publicId);

    const publicRef = db
      .collection("publicPets")
      .doc(publicId);

    const [petSnap, linkSnap, publicSnap] =
      await Promise.all([
        tx.get(petRef),
        tx.get(linkRef),
        tx.get(publicRef),
      ]);

    // Verify deletion lock is still valid.
    if (
      !petSnap.exists ||
      petSnap.get("ownerId") !== uid ||
      petSnap.get("publicId") !== publicId ||
      petSnap.get("deletionStatus") !== "deleting" ||
      petSnap.get("deletionToken") !== deletionToken ||
      millis(petSnap.get("deletionLeaseUntil")) <= Date.now()
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Invalid deletion state."
      );
    }

    // Prevent deletion of another pet's QR identity.
    if (
      linkSnap.exists &&
      linkSnap.get("petId") !== petId
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Public QR identity conflict."
      );
    }

    if (publicSnap.exists && !linkSnap.exists) {
      throw new HttpsError(
        "failed-precondition",
        "Public QR mapping requires administrator review."
      );
    }

    // Delete both documents atomically.
    if (publicSnap.exists) {
      tx.delete(publicRef);
    }

    if (linkSnap.exists) {
      tx.delete(linkRef);
    }
  });
}

      // 3. DELETE HEALTH RECORDS
      for (const name of [
        "vaccinations",
        "appointments",
        "medicalNotes",
      ]) {
        await deleteQueryDocuments(
          petRef.collection(name)
        );
      }

      // 4. DELETE REMINDERS
      await deleteQueryDocuments(
        db.collection("reminders")
          .where("petId", "==", petId)
      );

      // 5. DELETE FINDER REPORTS
      await deleteQueryDocuments(
        db.collection("foundPetReports")
          .where("petId", "==", petId)
      );

     // 6. Finder report rate-limit cleanup is deferred.
// Avoid deleting rate-limit records based solely on publicId.

      // 7. DELETE OTP CHALLENGE
      await challengeReference(uid, petId).delete();

      // 8. DELETE LOST PET ACTIVITY LOGS
      await deleteQueryDocuments(
        db.collection("lostPetActivityLogs")
          .where("petId", "==", petId)
      );

      // 9. DELETE PET PROFILE PHOTOS
      await storage.bucket().deleteFiles({
        prefix: `pet_photos/${petId}/`,
        force: true,
      });
      await storage.bucket().deleteFiles({
        prefix: `diary_photos/${petId}/`,
        force: true,
      });

      // 10. FINALIZE DELETION AND RECORD AUDIT
      await db.runTransaction(async (tx) => {
        const snap = await tx.get(petRef);

        if (
          !snap.exists ||
          snap.get("ownerId") !== uid ||
          snap.get("deletionStatus") !== "deleting" ||
          snap.get("deletionToken") !== deletionToken ||
          millis(snap.get("deletionLeaseUntil")) <=
            Date.now()
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Deletion lease expired or changed. Please retry later."
          );
        }

        const auditRef = db
          .collection("petDeletionAuditLogs")
          .doc();

        tx.create(auditRef, {
          action: "PET_DELETED",
          createdAt: FieldValue.serverTimestamp(),
        });

        tx.delete(petRef);
      });

      return {
        success: true,
        message: "Pet deleted successfully.",
      };

    } catch (error) {
      logger.error("Pet deletion cleanup failed", {
        petId,
        errorMessage: error?.message ?? String(error),
      });

      if (error instanceof HttpsError) {
        throw error;
      }

      throw new HttpsError(
        "internal",
        "Pet deletion could not be completed. Please retry after 12 minutes."
      );
    }
  }
);

// Remove an upload that finishes after its diary entry or pet is deleted.
exports.cleanupAbandonedDiaryPhoto = onObjectFinalized({ retry: true }, async (event) => {
  const { name, bucket, generation } = event.data;
  if (bucket !== storage.bucket().name || !name || generation == null) return;
  const path = /^diary_photos\/([^/]+)\/([^/]+)\/([A-Za-z0-9]{20}[.](?:jpg|png|webp))$/.exec(name);
  if (!path) return;
  const petRef = db.collection("pets").doc(path[1]);
  const [pet, entry] = await Promise.all([
    petRef.get(),
    petRef.collection("medicalNotes").doc(path[2]).get(),
  ]);
  const data = entry.data();
  if (pet.exists && pet.get("deletionStatus") !== "deleting" && data &&
      (!data.entryKind || data.entryKind === "diary") && data.photoDeleting !== true &&
      [data.photoPaths, data.pendingPhotoPaths].some((list) =>
        Array.isArray(list) && list.includes(name))) {
    return;
  }
  await storage.bucket(bucket).file(name, {
    preconditionOpts: { ifGenerationMatch: generation },
  }).delete({ ignoreNotFound: true }).catch((error) => {
    if (Number(error.code) !== 412) throw error;
  });
});


 // ==========================================
 // FUNCTION 8: AUTOMATIC REMINDER NOTIFICATIONS
 // ==========================================

exports.saveReminderSchedule = onCall({ region: REGION }, (request) =>
  saveReminderSchedule(db, request.auth?.uid, request.data ?? {})
);

if (isEmulator) {
  exports.runLocalReminderNotifications = onCall({ region: REGION }, async (request) => {
    await requireAdministrator(request);
    return processDueReminderNotifications(db);
  });
}

exports.generateReminderNotifications = onSchedule(
  {
    schedule: "* * * * *",
    region: REGION,
    timeZone: "Asia/Kuala_Lumpur",
    maxInstances: 1,
    timeoutSeconds: 120,
  },
  async () => {
    const counts = await processDueReminderNotifications(db);
    logger.info("Reminder notification generation completed", counts);
  }
);


// ==========================================
// FUNCTION 9: REGISTER FCM DEVICE TOKEN
// ==========================================

exports.registerDeviceToken = onCall(
  {
    region: REGION,
    maxInstances: 3,
    concurrency: 10,
    timeoutSeconds: 30,
  },
  async (request) => {
    const uid = requireAuth(request);

    // Require a verified and active account.
    const user = await getAuth().getUser(uid);

    if (user.disabled || !user.emailVerified) {
      throw new HttpsError(
        "permission-denied",
        "Please verify your account first."
      );
    }

    const token = request.data?.token;

    // Validate FCM token input.
    if (
      typeof token !== "string" ||
      token.length < 20 ||
      token.length > 4096 ||
      /\s/.test(token)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid device token."
      );
    }

    // Generate a deterministic document ID.
    const tokenHash = crypto
      .createHash("sha256")
      .update(token)
      .digest("hex");

    const tokenRef = db
      .collection("deviceTokens")
      .doc(tokenHash);


await db.runTransaction(async (tx) => {
  const snapshot = await tx.get(tokenRef);

  // Prevent another account from claiming
  // an already registered device token.
  if (
    snapshot.exists &&
    snapshot.get("userId") !== uid
  ) {
    throw new HttpsError(
      "permission-denied",
      "Device token belongs to another account."
    );
  }

  tx.set(tokenRef, {

        userId: uid,
        token,
        platform: "android",
        createdAt:
          snapshot.exists &&
          snapshot.get("userId") === uid
            ? snapshot.get("createdAt") ||
              FieldValue.serverTimestamp()
            : FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });

    return {
      success: true,
      message: "Device registered successfully.",
    };
  }
);


// ==========================================
// FUNCTION 10: UNREGISTER FCM DEVICE TOKEN
// ==========================================

exports.unregisterDeviceToken = onCall(
  {
    region: REGION,
    maxInstances: 3,
    concurrency: 10,
    timeoutSeconds: 30,
  },
  async (request) => {
    const uid = requireAuth(request);

    const token = request.data?.token;

    if (
      typeof token !== "string" ||
      token.length < 20 ||
      token.length > 4096 ||
      /\s/.test(token)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid device token."
      );
    }

    const tokenHash = crypto
      .createHash("sha256")
      .update(token)
      .digest("hex");

    const tokenRef = db
      .collection("deviceTokens")
      .doc(tokenHash);

    await db.runTransaction(async (tx) => {
      const snapshot = await tx.get(tokenRef);

      if (!snapshot.exists) {
        return;
      }

      // Only the associated user can remove it.
      if (snapshot.get("userId") !== uid) {
        throw new HttpsError(
          "permission-denied",
          "Device access denied."
        );
      }

      tx.delete(tokenRef);
    });

    return {
      success: true,
      message: "Device unregistered successfully.",
    };
  }
);


// ==========================================
// FUNCTION 11: SEND AUTOMATIC PUSH NOTIFICATION
// ==========================================

exports.sendPushNotification = onDocumentCreated(
  {
    document: "notifications/{notificationId}",
    region: REGION,
    maxInstances: 3,
    timeoutSeconds: 60,
  },
  async (event) => {
    const snapshot = event.data;

    if (!snapshot) return;

    const notification = snapshot.data();
    const userId = notification.userId;

    if (typeof userId !== "string" || !userId) {
      return;
    }

    // Retrieve devices registered to this owner.
    const devices = await db
      .collection("deviceTokens")
      .where("userId", "==", userId)
      .get();

    if (devices.empty) {
      logger.info("No registered devices for notification.");
      return;
    }

    // Keep push content generic for privacy.
    const title = "PawLink";
    const body = "You have a new alert. Open PawLink to view it.";

    let sent = 0;
    let failed = 0;

    for (const device of devices.docs) {
      const token = device.get("token");

      if (typeof token !== "string" || !token) {
        continue;
      }

      if (isEmulator) {
        logger.info("Simulated FCM delivery", { notificationId: snapshot.id });
        sent++;
        continue;
      }

      try {
        await getMessaging().send({
          token: token,

          notification: {
            title: title,
            body: body,
          },

          data: {
            notificationId: snapshot.id,
          },

          android: {
            priority: "high",
            ttl: 300000,

            notification: {
              channelId: "pawlink_alerts",
              sound: "default",
              tag: snapshot.id,
            },
          },
        });

        sent++;
      } catch (error) {
        failed++;

        // Remove expired or invalid FCM tokens.
        if (
          error.code ===
            "messaging/registration-token-not-registered" ||
          error.code ===
            "messaging/invalid-registration-token"
        ) {
          await db.runTransaction(async (tx) => {
            const current = await tx.get(device.ref);

            if (
              current.exists &&
              current.get("userId") === userId &&
              current.get("token") === token
            ) {
              tx.delete(device.ref);
            }
          });
        }

        logger.warn("Push notification delivery failed.", {
          code: error.code || "unknown",
        });
      }
    }

    logger.info("Push notification processing completed.", {
      sent,
      failed,
    });
  }
);


// ==========================================
// FUNCTION 12: ENSURE PET QR IDENTITY
// ==========================================

Object.assign(exports, qrTagEndpoints({
  db, auth: getAuth(), options: functionOptions, isEmulator,
  sendCode: async (email, action, code) => {
    const resend = new Resend(resendApiKey.value());
    const response = await resend.emails.send({
      from: "PawLink Security <security@mypawlink.xyz>",
      to: [email],
      subject: "PawLink QR tag verification",
      text: "To " + action + " your PawLink QR tag, use verification code " + code +
        ". It expires in 5 minutes. If you did not request this, ignore this email.",
    });
    return !response.error && Boolean(response.data?.id);
  },
  requireAuth, requirePetId, requireOTP, generateOTP, hashOTP, verifyHash,
  currentRateWindow, rateReference, challengeReference,
  expiryMs: OTP_EXPIRY_MS, cooldownMs: OTP_COOLDOWN_MS,
  maxRequests: MAX_REQUESTS_PER_HOUR, maxFailures: MAX_FAILURES_PER_HOUR, maxAttempts: MAX_OTP_ATTEMPTS,
}));

exports.ensurePetQRIdentity = onCall(
  {
    region: REGION,
    maxInstances: 3,
    concurrency: 10,
    timeoutSeconds: 30,
  },
  async (request) => {
    const uid = requireAuth(request);
    const petId = requirePetId(request.data);
    const reconcileOnly = request.data?.reconcileOnly === true;

    // Require a verified and active account.
    const user = await getAuth().getUser(uid);

    if (user.disabled || !user.emailVerified) {
      throw new HttpsError(
        "permission-denied",
        "Please verify your account first."
      );
    }

    const petRef = petReference(petId);

    return await db.runTransaction(async (tx) => {
      const petSnap = await tx.get(petRef);

      // Verify pet ownership.
      if (
        !petSnap.exists ||
        petSnap.get("ownerId") !== uid
      ) {
        throw new HttpsError(
          "permission-denied",
          "Pet not found or access denied."
        );
      }

      // Prevent QR creation during pet deletion.
      if (
        petSnap.get("deletionStatus") === "deleting"
      ) {
        throw new HttpsError(
          "failed-precondition",
          "This pet is currently being deleted."
        );
      }

      const pet = petSnap.data();

      let publicId = pet.publicId;
      const hasPublicId = Object.prototype.hasOwnProperty.call(
        pet,
        "publicId"
      );

      if (reconcileOnly && !hasPublicId) {
  throw new HttpsError(
    "failed-precondition",
    "No active QR tag to synchronize."
  );
}

      if (!hasPublicId && (pet.qrTagVersion ?? 0) > 0) {
        throw new HttpsError("failed-precondition", "Request verification to issue a new QR tag.");
      }

      // Preserve an existing public ID.
      if (hasPublicId) {
        if (
          typeof publicId !== "string" ||
          !/^[A-Za-z0-9]{20,128}$/.test(publicId)
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Invalid existing public QR identifier."
          );
        }
      } else {
        // Generate a cryptographically random identifier.
        publicId = crypto.randomBytes(24).toString("hex");
      }

      const linkRef = db
        .collection("publicPetLinks")
        .doc(publicId);

      const publicRef = db
        .collection("publicPets")
        .doc(publicId);

      // Complete all reads before writing.
      const [linkSnap, publicSnap, retired] = await tx.getAll(linkRef, publicRef, retiredTagRef(db, publicId));
      if (retired.exists) throw new HttpsError("aborted", "Could not allocate a QR tag. Retry this action.");

      if (
  reconcileOnly &&
  (!linkSnap.exists || !publicSnap.exists)
) {
  throw new HttpsError(
    "failed-precondition",
    "Public QR mapping requires review."
  );
}

      // Never claim another pet's public identity.
      if (
        linkSnap.exists &&
        linkSnap.get("petId") !== petId
      ) {
        throw new HttpsError(
          "failed-precondition",
          "Public QR identity conflict."
        );
      }

      // Do not claim an existing unmapped public profile.
      if (publicSnap.exists && !linkSnap.exists) {
        throw new HttpsError(
          "failed-precondition",
          "Public QR mapping requires administrator review."
        );
      }

      // Reject unexpected collisions for new IDs.
      if (
        !hasPublicId &&
        (linkSnap.exists || publicSnap.exists)
      ) {
        throw new HttpsError(
          "aborted",
          "Unable to allocate QR identity. Please retry."
        );
      }

      const publicFields = publicPetFields(pet, petId);
      if (!hasPublicId) {
        tx.update(petRef, { publicId, qrTagVersion: 1 });
        writeQrTagAudit(tx, db, {
          ownerId: uid, petId, action: "QR_TAG_ISSUED", previousVersion: 0,
          version: 1, lostMode: pet.lostMode === true,
        });
      }

      // Create the private mapping only when missing.
      if (!linkSnap.exists) {
        tx.create(linkRef, {
          petId,
        });
      }

      // Create or synchronize the public profile.
      if (!publicSnap.exists) {
        tx.create(publicRef, {
          ...publicFields,
          lostPetMode: pet.lostMode === true,
        });
      } else {
  // Reconcile approved public fields without changing Lost Pet Mode.
  const updates = {};

  for (const [field, value] of Object.entries(publicFields)) {
    if (publicSnap.get(field) !== value) {
      updates[field] = value;
    }
  }

  // Remove an outdated photo reference if validation fails.
  if (
    !publicFields.photoUrl &&
    publicSnap.get("photoUrl") !== undefined
  ) {
    updates.photoUrl = FieldValue.delete();
  }

  if (Object.keys(updates).length > 0) {
    tx.update(publicRef, updates);
  }
}

      return {
        success: true,
        publicId,
        message: "Pet QR identity is ready.",
      };
    });
  }
);


// ==========================================
// FUNCTION 13: SYNC PUBLIC PET PROFILE
// ==========================================

exports.syncPublicPetProfile = onDocumentUpdated(
  {
    document: "pets/{petId}",
    region: REGION,
    maxInstances: 3,
    timeoutSeconds: 60,
    retry: true,
  },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();

    if (!before || !after) return;

    const petId = event.params.petId;

    const allowedFields = [
      "name",
      "species",
      "breed",
      "gender",
    ];

    // Run only when approved public fields change.
    const hasChanges = allowedFields.some(
      (field) => before[field] !== after[field]
    );

    if (!hasChanges && before.photoUrl === after.photoUrl) return;

    const petRef = petReference(petId);

    const result = await db.runTransaction(async (tx) => {
      // Read the latest pet data instead of relying
      // on potentially outdated event data.
      const petSnap = await tx.get(petRef);

      if (!petSnap.exists) return "missing-pet";

      if (
        petSnap.get("deletionStatus") === "deleting"
      ) {
        return "deleting";
      }

      const pet = petSnap.data();
      const publicId = pet.publicId;

      if (
        typeof publicId !== "string" ||
        !/^[A-Za-z0-9]{20,128}$/.test(publicId)
      ) {
        return "missing-public-id";
      }

      const linkRef = db
        .collection("publicPetLinks")
        .doc(publicId);

      const publicRef = db
        .collection("publicPets")
        .doc(publicId);

      const [linkSnap, publicSnap, retired] = await tx.getAll(
        linkRef, publicRef, retiredTagRef(db, publicId),
      );

      if (
        !linkSnap.exists ||
        linkSnap.get("petId") !== petId ||
        retired.exists
      ) {
        return "invalid-mapping";
      }

      if (!publicSnap.exists) {
        return "missing-public-profile";
      }

      const updates = {};

      for (const field of allowedFields) {
        const value = pet[field];

        if (
          typeof value !== "string" ||
          value.trim().length === 0 ||
          value.length > 250
        ) {
          return "invalid-public-fields";
        }

        if (publicSnap.get(field) !== value) {
          updates[field] = value;
        }
      }

      const photoUrl = publicPetPhoto(pet, petId);
      if (photoUrl) {
        if (publicSnap.get("photoUrl") !== photoUrl) updates.photoUrl = photoUrl;
      } else if (publicSnap.get("photoUrl") !== undefined) {
        updates.photoUrl = FieldValue.delete();
      }

      if (Object.keys(updates).length === 0) {
        return "unchanged";
      }

      // Update public fields only.
      // Never modify Lost Pet Mode or owner details.
      tx.update(publicRef, updates);

      return "synchronized";
    });

    logger.info("Public pet profile sync completed.", {
      result,
    });
  }
);
