"use strict";

const { createHash } = require("node:crypto");
const { FieldValue, Timestamp } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");
const { retiredTagRef } = require("../qr-tag-lifecycle");
const { maxPhoto } = require("../found-pet-image");
const { maxVideo } = require("../found-pet-video");

const minute = 60000;
const photoTypes = new Set(["image/jpeg", "image/png", "image/webp"]);
const videoTypes = new Set(["video/mp4", "video/quicktime", "video/webm"]);
const fail = (code, message) => { throw new HttpsError(code, message); };
const hash = value => createHash("sha256").update(value).digest("hex");
const ts = value => Timestamp.fromMillis(value);

function parseManifest(attachments) {
  if (!Array.isArray(attachments) || attachments.length < 1 || attachments.length > 4) {
    fail("invalid-argument", "Choose up to three photos and one video.");
  }
  let photos = 0;
  let video = false;
  let total = 0;
  const slots = attachments.map(item => {
    if (!item || typeof item !== "object" || Array.isArray(item)) {
      fail("invalid-argument", "Invalid media attachment.");
    }
    const { contentType, size } = item;
    const isVideo = videoTypes.has(contentType);
    if ((!isVideo && !photoTypes.has(contentType)) ||
        !Number.isSafeInteger(size) || size < 1 || size > (isVideo ? maxVideo : maxPhoto) ||
        (isVideo ? video : photos >= 3)) {
      fail("invalid-argument", "An attachment exceeds the size, count or type limit.");
    }
    total += size;
    const id = isVideo ? "slot3" : "slot" + photos++;
    if (isVideo) video = true;
    return { id, size, contentType, kind: isVideo ? "video" : "photo" };
  });
  if (total > 35_000_000) fail("invalid-argument", "Attachments must total 35 MB or less.");
  return { slots, total };
}

function sessionId(key) {
  if (typeof key !== "string" || !/^[a-f0-9]{64}$/.test(key)) {
    fail("invalid-argument", "Invalid report draft.");
  }
  return hash(key);
}

function acceptsPet(settings, petId) {
  const until = settings.get("acceptanceUntil")?.toMillis?.();
  return settings.get("acceptancePetId") === petId &&
    Number.isFinite(until) && Date.now() < until;
}

function attachmentManifest(slots, processed) {
  if (!Array.isArray(processed) || processed.length !== slots.length) {
    fail("failed-precondition", "Not all attachments were verified.");
  }
  return slots.map(slot => {
    const item = processed.find(candidate => candidate.id === slot.id);
    const video = slot.kind === "video";
    const maxSide = video ? 1280 : 1600;
    if (!item || typeof item.generation !== "string" || !/^\d+$/.test(item.generation) ||
        !Number.isSafeInteger(item.bytes) || item.bytes < 1 ||
        item.bytes > (video ? maxVideo : maxPhoto) ||
        ![item.width, item.height].every(size => Number.isSafeInteger(size) && size > 0 && size <= maxSide) ||
        (video && (!Number.isSafeInteger(item.durationMs) || item.durationMs < 1 || item.durationMs > 30000))) {
      fail("failed-precondition", "An attachment could not be verified.");
    }
    return {
      id: slot.id, kind: slot.kind, contentType: video ? "video/mp4" : "image/jpeg",
      bytes: item.bytes, width: item.width, height: item.height,
      ...(video && { durationMs: item.durationMs }),
    };
  });
}

function canPublish(config, settings, draft) {
  return settings.get("publicationEnabled") === true &&
    (config.staging || (Number.isSafeInteger(settings.get("admissionEpoch")) &&
      settings.get("admissionEpoch") >= 0 &&
      (!draft || draft.admissionEpoch === settings.get("admissionEpoch"))));
}

function createMediaLedger({ db, config, parseFoundPetReport, writeFoundPetReport }) {
  const { appId, drafts, control, quotas, bindings, staging } = config;
  const ref = key => db.collection(drafts).doc(sessionId(key));
  const flag = db.doc(control);

  function authorizedApp(request) {
    if (request.app?.appId !== appId) fail("permission-denied", "App verification is required.");
    return appId;
  }

  async function state(tx, publicId, draft) {
    const [link, publicPet, retired] = await tx.getAll(
      db.doc("publicPetLinks/" + publicId), db.doc("publicPets/" + publicId),
      retiredTagRef(db, publicId),
    );
    const petId = link.get("petId");
    if (retired.exists || publicPet.get("lostPetMode") !== true ||
        typeof petId !== "string" || !/^[A-Za-z0-9-]{10,128}$/.test(petId)) {
      fail("failed-precondition", "This pet is unavailable.");
    }
    const pet = await tx.get(db.doc("pets/" + petId));
    const ownerId = pet.get("ownerId");
    if (!ownerId || pet.get("publicId") !== publicId || pet.get("lostMode") !== true ||
        pet.get("deletionStatus") === "deleting" ||
        (draft && (draft.petId !== petId || draft.ownerId !== ownerId ||
          !pet.updateTime.isEqual(draft.petVersion)))) {
      fail("failed-precondition", "Lost Mode or the pet changed. Start a new report.");
    }
    return { pet, petId, ownerId };
  }

  async function reserve(request) {
    authorizedApp(request);
    const { draftKey, report: input, attachments } = request.data ?? {};
    const report = parseFoundPetReport(input ?? {});
    const { slots, total } = parseManifest(attachments);
    const fingerprint = hash(JSON.stringify([report, slots]));
    const doc = ref(draftKey);
    return db.runTransaction(async tx => {
      const [settings, existing] = await tx.getAll(flag, doc);
      if (settings.get("reservationsEnabled") !== true || !canPublish(config, settings)) {
        fail("unavailable", "Photo and video reporting is currently unavailable.");
      }
      const now = Date.now();
      const previous = existing.data();
      if (previous) {
        if (previous.fingerprint !== fingerprint) fail("already-exists", "This draft has different contents.");
        if (previous.state === "committed") return { committedReportId: previous.reportId };
        if (!canPublish(config, settings, previous)) fail("failed-precondition", "This draft is unavailable.");
        if (previous.state === "queued" && previous.expiresAt.toMillis() > now) {
          await state(tx, report.publicId, previous);
          return { processing: true };
        }
        if (previous.state !== "reserved" || previous.uploadExpiresAt.toMillis() <= now) {
          fail("failed-precondition", "This draft no longer accepts uploads.");
        }
        await state(tx, report.publicId, previous);
        if (staging && !acceptsPet(settings, previous.petId)) fail("unavailable", "Media acceptance is closed.");
        return { sessionId: doc.id, slots: previous.slots, uploadExpiresAt: previous.uploadExpiresAt.toMillis() };
      }
      const { pet, petId, ownerId } = await state(tx, report.publicId);
      if (staging && !acceptsPet(settings, petId)) fail("unavailable", "Media acceptance is closed.");
      const date = new Date(now).toISOString();
      const daily = db.doc(quotas + "/day-" + date.slice(0, 10));
      const perPet = db.doc(quotas + "/pet-" + petId);
      const period = db.doc(quotas + (staging ? "/pilot" : "/month-" + date.slice(0, 7)));
      const [day, petLedger, periodLedger] = await tx.getAll(daily, perPet, period);
      const recent = (petLedger.get("reservations") ?? []).filter(item => item.at > now - 30 * minute);
      const active = recent.filter(item => item.until > now);
      const used = day.get("bytes") ?? 0;
      const count = periodLedger.get("reserved") ?? 0;
      const dayCount = day.get("reserved") ?? 0;
      const monthBytes = (periodLedger.get("bytes") ?? 0) + total;
      if (used + total > 100_000_000 || (staging ? count >= 20 :
        dayCount >= 20 || count >= 60 || monthBytes > 2_000_000_000) ||
          recent.length >= 3 || active.length >= 2 ||
          active.reduce((sum, item) => sum + item.bytes, total) > 70_000_000) {
        fail("resource-exhausted", "The media quota has been reached. Try a text report.");
      }
      const expiresAt = now + 15 * minute;
      const uploadExpiresAt = staging
        ? Math.min(now + 5 * minute, settings.get("acceptanceUntil").toMillis())
        : now + 5 * minute;
      tx.create(doc, {
        state: "reserved", ownerId, petId, petVersion: pet.updateTime, report, fingerprint, slots,
        reportId: db.collection("foundPetReports").doc().id, expiresAt: ts(expiresAt),
        uploadExpiresAt: ts(uploadExpiresAt), cleanupAt: ts(expiresAt),
        ...(!staging && { admissionEpoch: settings.get("admissionEpoch") }),
      });
      tx.set(daily, { bytes: used + total, ...(!staging && { reserved: dayCount + 1 }) });
      tx.set(period, { reserved: count + 1, ...(!staging && { bytes: monthBytes }) });
      tx.set(perPet, { reservations: [...recent, { at: now, until: expiresAt, bytes: total }] });
      return { sessionId: doc.id, slots, uploadExpiresAt };
    });
  }

  async function queue(request) {
    authorizedApp(request);
    const doc = ref(request.data?.draftKey);
    return db.runTransaction(async tx => {
      const [settings, snapshot] = await tx.getAll(flag, doc);
      const draft = snapshot.data();
      if (draft?.state === "committed") return { committedReportId: draft.reportId };
      if (!canPublish(config, settings, draft) ||
          !["reserved", "queued"].includes(draft?.state) || draft.expiresAt.toMillis() <= Date.now()) {
        fail("failed-precondition", "This draft is unavailable.");
      }
      await state(tx, draft.report.publicId, draft);
      if (draft.state === "reserved") tx.update(doc, { state: "queued" });
      return { sessionId: doc.id, state: "queued" };
    });
  }

  async function cancel(request) {
    authorizedApp(request);
    const doc = ref(request.data?.draftKey);
    await db.runTransaction(async tx => {
      const draft = (await tx.get(doc)).data();
      if (!["reserved", "queued"].includes(draft?.state)) return;
      tx.update(doc, {
        state: "cancelled", cleanupAt: ts(Math.max(Date.now() + 180000, draft.uploadExpiresAt.toMillis())),
      });
    });
    return { cancelled: true };
  }

  async function status(request) {
    authorizedApp(request);
    const [snapshot, settings] = await db.getAll(ref(request.data?.draftKey), flag);
    const current = snapshot.data();
    return {
      success: current?.state === "committed",
      processing: current?.state === "queued" && current.expiresAt.toMillis() > Date.now() &&
        (staging || canPublish(config, settings, current)),
    };
  }

  async function publish(id, processed) {
    if (typeof id !== "string" || !/^[a-f0-9]{64}$/.test(id)) fail("invalid-argument", "Invalid draft.");
    const doc = db.collection(drafts).doc(id);
    return db.runTransaction(async tx => {
      const [settings, snapshot] = await tx.getAll(flag, doc);
      const draft = snapshot.data();
      if (draft?.state === "committed") return draft.reportId;
      if (!canPublish(config, settings, draft) || draft?.state !== "queued" ||
          draft.expiresAt.toMillis() <= Date.now()) {
        fail("failed-precondition", "This draft cannot be published.");
      }
      const { pet, petId, ownerId } = await state(tx, draft.report.publicId, draft);
      const manifest = attachmentManifest(draft.slots, processed);
      const rateDoc = db.doc(quotas + "/publish-" + petId);
      const rate = await tx.get(rateDoc);
      const now = Date.now();
      const recent = (rate.get("times") ?? []).filter(at => at > now - 30 * minute);
      if (recent.length >= 3) fail("resource-exhausted", "Too many reports. Try again later.");
      const report = db.collection("foundPetReports").doc(draft.reportId);
      writeFoundPetReport(tx, report, draft.report, petId, ownerId, pet, manifest);
      tx.create(db.doc(bindings + "/" + report.id), {
        sessionId: doc.id, processed: processed.map(({ id, generation }) => ({ id, generation })),
      });
      tx.set(rateDoc, { times: [...recent, now] });
      tx.update(doc, {
        state: "committed", committedAt: FieldValue.serverTimestamp(),
        report: FieldValue.delete(), cleanupAt: ts(Math.max(now, draft.uploadExpiresAt.toMillis())),
      });
      return report.id;
    });
  }

  return { reserve, queue, cancel, status, publish };
}

module.exports = { createMediaLedger, canPublish };
