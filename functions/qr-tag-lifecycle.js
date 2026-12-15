"use strict";

const crypto = require("node:crypto");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { FieldValue, Timestamp } = require("firebase-admin/firestore");

const publicIdPattern = /^[A-Za-z0-9]{20,128}$/;
const recoverableIdPattern = /^[A-Za-z0-9_-]{1,128}$/;
const actions = {
  replace: "QR_TAG_REPLACED",
  recover: "QR_TAG_REPLACED",
  revoke: "QR_TAG_REVOKED",
  issue: "QR_TAG_ISSUED",
};
const fail = (code, message) => { throw new HttpsError(code, message); };
const ts = (ms) => Timestamp.fromMillis(ms);
const millis = (value) => value?.toMillis?.() ?? 0;
const keyFor = (...values) => crypto.createHash("sha256").update(JSON.stringify(values)).digest("hex");

function retiredTagRef(db, id) {
  return db.doc("revokedPetQrTags/" + keyFor(id));
}

function publicPetPhoto(pet, petId) {
  if (typeof pet.photoUrl !== "string" || pet.photoUrl.length > 2048) return null;
  let url;
  try { url = new URL(pet.photoUrl); } catch { return null; }
  const config = JSON.parse(process.env.FIREBASE_CONFIG || "{}");
  const bucket = config.storageBucket || (process.env.FUNCTIONS_EMULATOR === "true" ? "demo-pawlink.appspot.com" : null);
  if (!bucket || url.username || url.password ||
      url.pathname !== "/v0/b/" + bucket + "/o/" + encodeURIComponent("pet_photos/" + petId + "/profile.jpg")) return null;
  const local = process.env.FUNCTIONS_EMULATOR === "true" && url.protocol === "http:" &&
    url.port === "9199" && ["localhost", "127.0.0.1", "10.0.2.2"].includes(url.hostname);
  if (!local && url.origin !== "https://firebasestorage.googleapis.com") return null;
  const version = url.searchParams.get("v");
  url.search = "?alt=media";
  if (version && /^\d{1,20}$/.test(version)) url.searchParams.set("v", version);
  url.hash = "";
  return url.toString();
}

function publicPetFields(pet, petId) {
  const publicFields = {};
  for (const field of ["name", "species", "breed", "gender"]) {
    const value = pet[field];
    if (typeof value !== "string" || !value.trim() || value.length > 250) {
      fail("failed-precondition", "Please complete the pet profile first.");
    }
    publicFields[field] = value;
  }
  const photoUrl = publicPetPhoto(pet, petId);
  return photoUrl ? { ...publicFields, photoUrl } : publicFields;
}

function writeQrTagAudit(tx, db, { ownerId, petId, action, version, lostMode, previousVersion }) {
  const ref = db.collection("lostPetActivityLogs").doc();
  tx.create(ref, {
    ownerId, petId, action, qrTagVersion: version, previousQrTagVersion: previousVersion,
    lostMode, createdAt: FieldValue.serverTimestamp(),
  });
}

function state(snapshot, uid) {
  if (!snapshot.exists || snapshot.get("ownerId") !== uid) {
    fail("permission-denied", "Pet not found or access denied.");
  }
  if (snapshot.get("deletionStatus") === "deleting") {
    fail("failed-precondition", "This pet is being deleted.");
  }
  const pet = snapshot.data();
  const version = pet.qrTagVersion ?? 0;
  const publicId = pet.publicId ?? null;
  if (!Number.isSafeInteger(version) || version < 0 || version >= Number.MAX_SAFE_INTEGER ||
      (publicId !== null && (typeof publicId !== "string" || !recoverableIdPattern.test(publicId)))) {
    fail("failed-precondition", "QR tag needs review.");
  }
  return { pet, version, publicId, lostMode: pet.lostMode === true };
}

function qrTagEndpoints({
  db, auth, options, isEmulator, sendCode, requireAuth, requirePetId, requireOTP,
  generateOTP, hashOTP, verifyHash, currentRateWindow, rateReference, challengeReference,
  expiryMs, cooldownMs, maxRequests, maxFailures, maxAttempts,
}) {
  async function account(request) {
    const uid = requireAuth(request);
    const user = await auth.getUser(uid);
    if (user.disabled || !user.emailVerified || !user.email) {
      fail("permission-denied", "A verified, enabled account is required.");
    }
    return user;
  }

  function parameters(data) {
    const petId = requirePetId(data);
    const { action, version } = data;
    if (typeof action !== "string" || !Object.hasOwn(actions, action) ||
        !Number.isSafeInteger(version) || version < 0) {
      fail("invalid-argument", "Choose a valid QR tag action.");
    }
    return { petId, action, version };
  }

  function checkAction(current, data, action, version) {
    if (current.version !== version) fail("aborted", "The QR tag changed. Refresh and try again.");
    if (action === "issue" ? (current.publicId !== null || version === 0) : current.publicId === null) {
      fail("failed-precondition", "This action is unavailable for the current tag.");
    }
    if (current.publicId !== null && (action === "recover") === publicIdPattern.test(current.publicId)) {
      fail("failed-precondition", "Choose an action matching the current QR tag status.");
    }
    if (current.lostMode && data.confirmedMissing !== true) {
      fail("failed-precondition", "Confirm the change while this pet is missing.");
    }
  }

  function refs(uid, petId) {
    const key = keyFor(uid, petId);
    return {
      pet: db.doc("pets/" + petId),
      challenge: db.doc("qrTagOtpChallenges/" + key),
      rate: rateReference(uid),
      mailbox: db.doc("demoQrTagMailbox/" + key),
    };
  }

  function digest(user, challenge, code) {
    return hashOTP(user.uid, JSON.stringify([
      "qr-tag-v1", challenge.petId, challenge.action, challenge.version, challenge.publicId,
      challenge.requestId, challenge.lostMode, user.email,
    ]), code);
  }

  async function requestCode(request) {
    const user = await account(request);
    const { petId, action, version } = parameters(request.data);
    const ref = refs(user.uid, petId);
    const code = generateOTP();
    const requestId = crypto.randomUUID();
    const challenge = await db.runTransaction(async (tx) => {
      const [pet, rateSnap] = await tx.getAll(ref.pet, ref.rate);
      const current = state(pet, user.uid);
      checkAction(current, request.data, action, version);
      const now = Date.now();
      const rate = currentRateWindow(rateSnap.data(), now);
      if (now - millis(rateSnap.get("lastQrRequestedAt")) < cooldownMs ||
          rate.requestCount >= maxRequests || rate.failureCount >= maxFailures) {
        fail("resource-exhausted", "Please wait before requesting another verification code.");
      }
      const draft = {
        uid: user.uid, petId, action, version, publicId: current.publicId,
        lostMode: current.lostMode, requestId, expiresAt: ts(now + expiryMs),
        attempts: 0, deliveryStatus: "pending",
      };
      tx.set(ref.rate, {
        uid: user.uid, windowStart: ts(rate.windowStart), requestCount: rate.requestCount + 1,
        failureCount: rate.failureCount, lastQrRequestedAt: ts(now),
      }, { merge: true });
      tx.set(ref.challenge, { ...draft, otpHash: digest(user, draft, code) });
      if (isEmulator) tx.delete(ref.mailbox);
      return draft;
    });

    let sent = isEmulator;
    if (!isEmulator) {
      try { sent = await sendCode(user.email, action, code); } catch { sent = false; }
    }
    const ready = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref.challenge);
      if (snap.get("requestId") !== requestId || millis(challenge.expiresAt) <= Date.now()) return false;
      tx.update(ref.challenge, sent
        ? { deliveryStatus: "sent" }
        : { deliveryStatus: "failed", otpHash: FieldValue.delete() });
      if (sent && isEmulator) {
        tx.set(ref.mailbox, { uid: user.uid, petId, action, requestId, code, expiresAt: challenge.expiresAt });
      }
      return sent;
    });
    if (!ready) fail("unavailable", "The verification code could not be delivered. Try again later.");
    return { requestId, expiresInSeconds: expiryMs / 1000 };
  }

  async function applyAction(request) {
    const user = await account(request);
    const { petId, action, version } = parameters(request.data);
    const code = requireOTP(request.data);
    const requestId = request.data.requestId;
    if (typeof requestId !== "string" || !/^[a-f0-9-]{36}$/.test(requestId)) {
      fail("invalid-argument", "A QR verification request is required.");
    }
    const ref = refs(user.uid, petId);
    const newId = action === "revoke" ? null : crypto.randomBytes(24).toString("hex");
    const result = await db.runTransaction(async (tx) => {
      const [petSnap, challengeSnap, rateSnap] = await tx.getAll(ref.pet, ref.challenge, ref.rate);
      const current = state(petSnap, user.uid);
      checkAction(current, request.data, action, version);
      const challenge = challengeSnap.data();
      const now = Date.now();
      if (!challenge || challenge.uid !== user.uid || challenge.petId !== petId ||
          challenge.action !== action || challenge.version !== version || challenge.requestId !== requestId ||
          challenge.publicId !== current.publicId || challenge.lostMode !== current.lostMode ||
          challenge.deliveryStatus !== "sent" || millis(challenge.expiresAt) <= now) {
        fail("failed-precondition", "This code has expired or no longer matches the action. Request a new code.");
      }
      const rate = currentRateWindow(rateSnap.data(), now);
      if (challenge.attempts >= maxAttempts || rate.failureCount >= maxFailures) {
        fail("resource-exhausted", "Too many verification attempts.");
      }
      if (!verifyHash(challenge.otpHash, digest(user, challenge, code))) {
        tx.update(ref.challenge, { attempts: challenge.attempts + 1 });
        tx.set(ref.rate, {
          uid: user.uid, windowStart: ts(rate.windowStart), requestCount: rate.requestCount,
          failureCount: rate.failureCount + 1,
        }, { merge: true });
        return null;
      }

      let old;
      if (current.publicId !== null) {
        old = {
          link: db.doc("publicPetLinks/" + current.publicId),
          profile: db.doc("publicPets/" + current.publicId),
          retired: retiredTagRef(db, current.publicId),
        };
        const [link, retired] = await tx.getAll(old.link, old.retired);
        if (link.get("petId") !== petId || retired.exists) {
          fail("failed-precondition", "QR tag mapping needs review.");
        }
      }
      let next;
      if (newId !== null) {
        next = { link: db.doc("publicPetLinks/" + newId), profile: db.doc("publicPets/" + newId) };
        const claims = await tx.getAll(next.link, next.profile, retiredTagRef(db, newId));
        if (claims.some((snap) => snap.exists)) fail("aborted", "Could not allocate a new tag. Retry this action.");
      }
      const fields = next ? publicPetFields(current.pet, petId) : null;
      const nextVersion = current.version + 1;

      if (old) {
        tx.create(old.retired, { retiredAt: FieldValue.serverTimestamp() });
        tx.delete(old.profile);
        tx.delete(old.link);
      }
      if (next) {
        tx.create(next.link, { petId });
        tx.create(next.profile, { ...fields, lostPetMode: current.lostMode });
      }
      tx.update(ref.pet, {
        publicId: newId ?? FieldValue.delete(),
        qrTagVersion: nextVersion,
      });
      tx.delete(ref.challenge);
      tx.delete(challengeReference(user.uid, petId));
      if (isEmulator) tx.delete(ref.mailbox);
      writeQrTagAudit(tx, db, {
        ownerId: user.uid, petId, action: actions[action], version: nextVersion,
        previousVersion: current.version, lostMode: current.lostMode,
      });
      return { success: true, version: nextVersion };
    });
    if (!result) fail("permission-denied", "Incorrect verification code.");
    return result;
  }

  return { requestQrTagOTP: onCall(options, requestCode), applyQrTagAction: onCall(options, applyAction) };
}

module.exports = { qrTagEndpoints, retiredTagRef, publicPetFields, publicPetPhoto, writeQrTagAudit };
