"use strict";

const crypto = require("node:crypto");

const { initializeApp } = require("firebase-admin/app");
const {
  getFirestore,
  Timestamp,
  FieldValue,
} = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");

const { Resend } = require("resend");

const {
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const { defineSecret } = require("firebase-functions/params");
const logger = require("firebase-functions/logger");

// ==========================================
// FIREBASE INITIALIZATION
// ==========================================

initializeApp();

const db = getFirestore();
const resendApiKey = defineSecret("RESEND_API_KEY");

// ==========================================
// CONFIGURATION
// ==========================================

const REGION = "asia-southeast1";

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
    !/^[A-Za-z0-9]{10,128}$/.test(petId)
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

function validateOwnership(snapshot, uid) {
  if (
    !snapshot.exists ||
    snapshot.get("ownerId") !== uid
  ) {
    throw new HttpsError(
      "permission-denied",
      "Pet not found or access denied."
    );
  }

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

      validateOwnership(petSnap, uid);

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
      });

      tx.set(challengeRef, {
        uid,
        petId,
        requestId,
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

    try {
      const resend = new Resend(resendApiKey.value());

      const response = await resend.emails.send({
        from: "PawLink <onboarding@resend.dev>",
        to: [user.email],
        subject: "PawLink Lost Pet Mode OTP",
        text:
          `Your PawLink verification code is ${code}.\n\n` +
          "This code expires in 5 minutes.\n\n" +
          "Do not share this code with anyone.\n\n" +
          "If you did not request this code, ignore this email.",
      });

     if (response.error || !response.data?.id) {
  logger.error("Resend rejected OTP email", {
    errorName: response.error?.name ?? "Unknown",
    errorMessage:
      response.error?.message ?? "No email ID returned",
    statusCode: response.error?.statusCode ?? null,
  });

  throw new Error(
    response.error?.message ||
    "Email provider rejected the request."
  );
}

      emailAccepted = true;
    } catch (error) {
  logger.error("OTP email delivery request failed", {
    uid,
    petId,
    requestId,
    errorMessage: error?.message ?? String(error),
    errorName: error?.name ?? "UnknownError",
  });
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
        });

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

    // Check the public pet and its private mapping.
    const [publicSnap, linkSnap] = await Promise.all([
      publicRef.get(),
      linkRef.get(),
    ]);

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
      !/^[A-Za-z0-9]{10,128}$/.test(petId)
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Invalid pet mapping."
      );
    }

    const petSnap = await db.collection("pets").doc(petId).get();

    if (
      !petSnap.exists ||
      petSnap.get("publicId") !== publicId ||
      petSnap.get("lostMode") !== true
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

    const userSnap = await db.collection("users").doc(ownerId).get();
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

      // Confirm ownership and obtain public ID.
      const publicId = validateOwnership(petSnap, uid);

      const publicRef = db
        .collection("publicPets")
        .doc(publicId);

      // Read public pet data before any writes.
      const publicSnap = await tx.get(publicRef);

      if (!publicSnap.exists) {
        throw new HttpsError(
          "failed-precondition",
          "Public pet profile not found."
        );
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

      tx.update(publicRef, {
        lostPetMode: false,
      });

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
    enforceAppCheck: true,
  },
  async (request) => {
    const data = request.data || {};
    const publicId = data.publicId;

    // ------------------------------------------
    // 1. Validate public pet ID
    // ------------------------------------------

    if (
      typeof publicId !== "string" ||
      !/^[A-Za-z0-9]{20,128}$/.test(publicId)
    ) {
      throw new HttpsError(
        "invalid-argument",
        "Invalid public pet ID."
      );
    }

    // ------------------------------------------
    // 2. Validate text inputs
    // ------------------------------------------

    function cleanText(value, maxLength) {
      if (value == null) return "";

      if (typeof value !== "string") {
        throw new HttpsError(
          "invalid-argument",
          "Invalid text input."
        );
      }

      const text = value.trim();

      if (text.length > maxLength) {
        throw new HttpsError(
          "invalid-argument",
          "Input exceeds allowed length."
        );
      }

      return text;
    }

    const finderName = cleanText(data.finderName, 80);
    const finderPhone = cleanText(data.finderPhone, 30);

    const locationDescription = cleanText(
      data.locationDescription,
      300
    );

    const message = cleanText(data.message, 1000);

    // ------------------------------------------
    // 3. Validate GPS coordinates
    // ------------------------------------------

    const latitude = data.latitude;
    const longitude = data.longitude;

    const hasLatitude =
      latitude !== null && latitude !== undefined;

    const hasLongitude =
      longitude !== null && longitude !== undefined;

    if (hasLatitude !== hasLongitude) {
      throw new HttpsError(
        "invalid-argument",
        "Both GPS coordinates are required."
      );
    }

    if (hasLatitude) {
      if (
        typeof latitude !== "number" ||
        typeof longitude !== "number" ||
        !Number.isFinite(latitude) ||
        !Number.isFinite(longitude) ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Invalid GPS coordinates."
        );
      }
    }

    if (!locationDescription && !hasLatitude) {
      throw new HttpsError(
        "invalid-argument",
        "Please provide a location."
      );
    }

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
      !/^[A-Za-z0-9]{10,128}$/.test(petId)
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
    // Maximum 3 reports per App Check token
    // per pet within a 30-minute window.
    //
    // This is a basic abuse-control mechanism,
    // not a guaranteed per-person limit.

    const token = request.rawRequest.headers[
      "x-firebase-appcheck"
    ];

    if (typeof token !== "string" || !token) {
      throw new HttpsError(
        "failed-precondition",
        "App verification is required."
      );
    }

    const tokenHash = crypto
      .createHash("sha256")
      .update(token)
      .digest("hex");

    const rateRef = db
      .collection("foundPetReportRateLimits")
      .doc(`${publicId}_${tokenHash}`);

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
      const [publicSnap, petSnap, rateSnap] =
        await Promise.all([
          tx.get(publicRef),
          tx.get(petRef),
          tx.get(rateRef),
        ]);

      if (!publicSnap.exists || !petSnap.exists) {
        throw new HttpsError(
          "not-found",
          "Pet profile not found."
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

      // Save found pet report.
      tx.create(reportRef, {
        publicId,
        petId,
        ownerId,

        finderName,
        finderPhone,

        locationDescription,

        latitude: hasLatitude ? latitude : null,
        longitude: hasLongitude ? longitude : null,

        message,

        status: "pending",

        createdAt: FieldValue.serverTimestamp(),
      });

      return {
        success: true,
        reportId: reportRef.id,
        message: "Found pet report submitted successfully.",
      };
    });

    return result;
  }
);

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

      // Only the report owner can update its status.
      if (reportSnap.get("ownerId") !== uid) {
        throw new HttpsError(
          "permission-denied",
          "You do not have permission to update this report."
        );
      }

      const currentStatus = reportSnap.get("status");

      // Prevent unexpected status transitions.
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