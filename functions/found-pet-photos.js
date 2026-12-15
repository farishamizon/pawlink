"use strict";

const assert = require("node:assert/strict");
const { createHash, randomUUID } = require("node:crypto");
const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentDeleted } = require("firebase-functions/v2/firestore");
const { onObjectFinalized } = require("firebase-functions/v2/storage");
const { FieldValue, Timestamp } = require("firebase-admin/firestore");
const { maxPhoto, sanitizePhoto } = require("./found-pet-image");
const { maxVideo, sanitizeVideo, verifyVideoWorker, videoAvailable } = require("./found-pet-video");

const project = "demo-pawlink";
const region = "asia-southeast1";
const videoOptions = { region: "asia-southeast1", concurrency: 1, maxInstances: 1, memory: "512MiB", timeoutSeconds: 120 };
const minute = 60_000;
const photoOptions = { region, concurrency: 1, maxInstances: 2, memory: "512MiB", timeoutSeconds: 60 };
const normalOptions = { region, concurrency: 10, maxInstances: 2, timeoutSeconds: 60 };
const sessions = "foundPetReportUploadSessions";

const hash = (value) => createHash("sha256").update(value).digest("hex");
const fail = (code, message) => { throw new HttpsError(code, message); };
const timestamp = (time) => Timestamp.fromMillis(time);
const generationOptions = (generation) => ({ preconditionOpts: { ifGenerationMatch: generation } });
const retryable = (error) => Number(error.code) === 404 || Number(error.code) === 412;
const mediaKind = (slot) => slot.kind ?? "photo";
const mediaType = (kind) => kind === "video" ? "video/mp4" : "image/jpeg";
const objectPath = (session, slot) => `found_report_media/${session.petId}/${session.reportId}/${slot.id}.${mediaKind(slot) === "video" ? "mp4" : "jpg"}`;
const terminal = (state) => ["cancelled", "rejected", "expired", "deleted"].includes(state);

function photoEndpoints({ db, auth, bucket, parseFoundPetReport, writeFoundPetReport }) {
  assert.equal(process.env.FUNCTIONS_EMULATOR, "true");
  assert.equal(process.env.GCLOUD_PROJECT, project);
  assert.equal(bucket.name, project + ".appspot.com");
  assert.equal(process.env.STORAGE_EMULATOR_HOST, "http://127.0.0.1:9199");

  function sessionRef(data) {
    const key = data?.draftKey;
    if (typeof key !== "string" || !/^[a-f0-9]{64}$/.test(key)) fail("invalid-argument", "Invalid photo draft.");
    return db.collection(sessions).doc(hash(key));
  }

  function checkedDraft(snapshot) {
    const session = snapshot.data();
    if (!session) fail("not-found", "Photo draft not found.");
    return session;
  }

  function assertOpen(session, forUpload = false) {
    if (session.state !== "reserved" || Date.now() >= (forUpload ? session.uploadExpiresAt : session.expiresAt).toMillis()) {
      fail("failed-precondition", "Photo draft expired or closed. Start a new draft.");
    }
  }

  async function activePet(tx, report, expected) {
    const link = await tx.get(db.doc("publicPetLinks/" + report.publicId));
    const petId = link.get("petId");
    if (typeof petId !== "string" || !/^[A-Za-z0-9-]{10,128}$/.test(petId)) {
      fail("failed-precondition", "This pet is unavailable.");
    }
    const [pet, publicPet] = await tx.getAll(db.doc("pets/" + petId), db.doc("publicPets/" + report.publicId));
    const ownerId = pet.get("ownerId");
    if (!pet.exists || !publicPet.exists || !ownerId || pet.get("publicId") !== report.publicId ||
        pet.get("deletionStatus") === "deleting" || pet.get("lostMode") !== true || publicPet.get("lostPetMode") !== true ||
        (expected && (petId !== expected.petId || ownerId !== expected.ownerId ||
          !pet.updateTime.isEqual(expected.petVersion)))) {
      fail("failed-precondition", "Lost Mode or the pet changed. Start a new report.");
    }
    return { pet, petId, ownerId };
  }

  const deleteGeneration = async (path, generation) => {
    await bucket.file(path, { generation, ...generationOptions(generation) }).delete({ ignoreNotFound: true })
      .catch((error) => { if (!retryable(error)) throw error; });
  };

  async function cleanup(ref, session) {
    for (const slot of session.slots) {
      const path = objectPath(session, slot);
      try {
        const [metadata] = await bucket.file(path).getMetadata();
        await deleteGeneration(path, metadata.generation);
      } catch (error) {
        if (!retryable(error)) throw error;
      }
    }
    await ref.update({ cleanupAt: FieldValue.delete(), report: FieldValue.delete(), cleanedAt: FieldValue.serverTimestamp() });
  }

  async function retire(ref, state, predicate) {
    const session = await db.runTransaction(async (tx) => {
      const current = (await tx.get(ref)).data();
      if (!current || !predicate(current)) return null;
      tx.update(ref, { state, cleanupAt: timestamp(Date.now()) });
      return current;
    });
    if (session) await cleanup(ref, session);
  }

  async function sweep() {
    const expired = await db.collection(sessions).where("cleanupAt", "<=", timestamp(Date.now())).limit(12).get();
    for (const doc of expired.docs) {
      const state = doc.get("state");
      await retire(doc.ref, terminal(state) ? state : "expired", (current) =>
        terminal(current.state) || (current.state === "reserved" && current.expiresAt.toMillis() <= Date.now()));
    }
    return { checked: expired.size };
  }

  async function currentAccount(request) {
    if (!request.auth) fail("unauthenticated", "Sign in to view this photo.");
    const account = await auth.getUser(request.auth.uid).catch((error) => {
      if (error.code === "auth/user-not-found") return null;
      throw error;
    });
    if (!account || account.disabled) fail("permission-denied", "This account is unavailable.");
    return account;
  }

  async function uploadMedia(data, kind) {
    const ref = sessionRef(data);
    const index = kind === "video" ? 3 : data.index;
    const image = kind === "video" ? data.video : data.image;
    const max = kind === "video" ? maxVideo : maxPhoto;
    if (kind === "video" && !videoAvailable()) fail("unavailable", "Local video processing is unavailable.");
    if (!Number.isInteger(index) || index < 0 || index > (kind === "video" ? 3 : 2) || typeof image !== "string" ||
        !image.length || image.length > Math.ceil(max / 3) * 4 || image.length % 4 !== 0) {
      fail("invalid-argument", "Invalid or oversized attachment.");
    }
    const bytes = Buffer.from(image, "base64");
    if (!bytes.length || bytes.length > max || bytes.toString("base64") !== image) {
      fail("invalid-argument", "Invalid or oversized attachment.");
    }
    const digest = hash(bytes);
    const claim = randomUUID();
    const draft = await db.runTransaction(async (tx) => {
      const session = checkedDraft(await tx.get(ref));
      assertOpen(session, true);
      const slot = session.slots.find((item) => item.id === "slot" + index);
      if (!slot || mediaKind(slot) !== kind || slot.size !== bytes.length) fail("invalid-argument", "Attachment does not match its reserved byte count.");
      if (slot.state === "ready" && slot.digest === digest) return null;
      if (slot.state !== "empty") fail("aborted", "Photo slot is busy or already used.");
      await activePet(tx, session.report, session);
      slot.state = "uploading";
      slot.claim = claim;
      tx.update(ref, { slots: session.slots });
      return session;
    });
    if (!draft) return { uploaded: true };
    const path = objectPath(draft, draft.slots.find((item) => item.id === "slot" + index));
    let generation;
    try {
      const { data: sanitized, info } = await (kind === "video" ? sanitizeVideo(bytes) : sanitizePhoto(bytes));
      const file = bucket.file(path);
      await file.save(sanitized, {
        resumable: false, validation: false, ...generationOptions(0),
        metadata: { contentType: mediaType(kind), cacheControl: "private, no-store" },
      });
      generation = (await file.getMetadata())[0].generation;
      assert(generation, "Missing uploaded object generation");
      await db.runTransaction(async (tx) => {
        const session = checkedDraft(await tx.get(ref));
        assertOpen(session, true);
        await activePet(tx, session.report, session);
        const slot = session.slots.find((item) => item.id === "slot" + index);
        if (slot.claim !== claim) fail("aborted", "Photo draft changed.");
        Object.assign(slot, {
          kind, state: "ready", digest, generation, bytes: sanitized.length,
          width: info.width, height: info.height,
          ...(kind === "video" ? { durationMs: info.durationMs } : {}),
        });
        delete slot.claim;
        tx.update(ref, { slots: session.slots });
      });
      return { uploaded: true };
    } catch (error) {
      if (generation) await deleteGeneration(path, generation);
      if (error instanceof HttpsError && error.code === "invalid-argument") {
        await retire(ref, "rejected", (session) => session.state === "reserved" && session.slots.find((item) => item.id === "slot" + index)?.claim === claim);
        throw error;
      }
      await db.runTransaction(async (tx) => {
        const session = (await tx.get(ref)).data();
        if (session?.state === "reserved" && session.slots.find((item) => item.id === "slot" + index)?.claim === claim) {
          const slot = session.slots.find((item) => item.id === "slot" + index);
          slot.state = "empty";
          delete slot.claim;
          tx.update(ref, { slots: session.slots });
        }
      });
      throw error;
    }
  }

  async function readMedia(request, kind) {
    const account = await currentAccount(request);
    const { reportId, attachmentId } = request.data ?? {};
    if (typeof reportId !== "string" || !/^[A-Za-z0-9]{20}$/.test(reportId) ||
        typeof attachmentId !== "string" || !(kind === "video" ? /^slot3$/ : /^slot[0-2]$/).test(attachmentId)) {
      fail("invalid-argument", "Invalid photo reference.");
    }
    const authorize = () => db.runTransaction(async (tx) => {
      const [report, binding] = await tx.getAll(db.doc("foundPetReports/" + reportId), db.doc("foundPetReportPhotoBindings/" + reportId));
      if (report.get("ownerId") !== account.uid || !binding.exists || report.get("deletionStatus") === "deleting" ||
          !report.get("attachments")?.some((attachment) => attachment.id === attachmentId && attachment.kind === kind)) {
        fail("permission-denied", "This photo is unavailable.");
      }
      const [pet, session] = await tx.getAll(db.doc("pets/" + report.get("petId")), db.doc(sessions + "/" + binding.get("sessionId")));
      const draft = session.data();
      const slot = draft?.slots.find((item) => item.id === attachmentId);
      if (pet.get("ownerId") !== account.uid || pet.get("deletionStatus") === "deleting" ||
          draft?.state !== "committed" || draft.ownerId !== account.uid || draft.petId !== pet.id ||
          draft.reportId !== reportId || slot?.state !== "ready" || mediaKind(slot) !== kind || !slot.generation) {
        fail("permission-denied", "This photo is unavailable.");
      }
      return { path: objectPath(draft, slot), generation: slot.generation, bytes: slot.bytes };
    });
    const photo = await authorize();
    const [bytes] = await bucket.file(photo.path, { generation: photo.generation }).download({ validation: false });
    if (bytes.length !== photo.bytes || bytes.length > (kind === "video" ? maxVideo : maxPhoto)) fail("internal", "Unexpected photo size.");
    await authorize();
    return { [kind === "video" ? "video" : "image"]: bytes.toString("base64") };
  }

  return {
    foundPetVideoAvailability: onCall(normalOptions, async () => ({ enabled: await verifyVideoWorker() })),

    reserveFoundPetPhotos: onCall(normalOptions, async ({ data }) => {
      const ref = sessionRef(data);
      const report = parseFoundPetReport(data.report ?? {});
      const sizes = data.sizes;
      const videoSize = data.videoSize ?? 0;
      if (!Number.isSafeInteger(videoSize) || videoSize < 0 || videoSize > maxVideo) {
        fail("invalid-argument", "Choose at most one video, at most 20 MB.");
      }
      if (videoSize && !await verifyVideoWorker()) fail("unavailable", "Local video processing is unavailable.");
      if (!Array.isArray(sizes) || (sizes.length < 1 && !videoSize) || sizes.length > 3 ||
          !sizes.every((size) => Number.isSafeInteger(size) && size > 0 && size <= maxPhoto)) {
        fail("invalid-argument", "Choose up to three photos, at most 5 MB each.");
      }
      const fingerprint = hash(JSON.stringify(videoSize ? [report, sizes, videoSize] : [report, sizes]));
      const total = sizes.reduce((sum, size) => sum + size, videoSize);
      if (total > 35_000_000) fail("invalid-argument", "Attachments must total 35 MB or less.");
      await sweep();
      return db.runTransaction(async (tx) => {
        const previous = (await tx.get(ref)).data();
        if (previous) {
          if (previous.fingerprint !== fingerprint) fail("already-exists", "This draft already has different contents.");
          if (previous.state === "committed") return { committedReportId: previous.reportId };
          assertOpen(previous);
          await activePet(tx, previous.report, previous);
          return { expiresAt: previous.uploadExpiresAt.toMillis() };
        }
        const { pet, petId, ownerId } = await activePet(tx, report);
        const now = Date.now();
        const quota = db.doc("foundPetPhotoQuotas/pet" + petId);
        const day = db.doc("foundPetPhotoQuotas/day" + new Date(now).toISOString().slice(0, 10));
        const [petQuota, globalQuota] = await tx.getAll(quota, day);
        const reservations = (petQuota.get("reservations") ?? []).filter((item) => item.at > now - 30 * minute);
        const active = reservations.filter((item) => item.until > now);
        const projectBytes = globalQuota.get("bytes") ?? 0;
        if (reservations.length >= 3 || active.length >= 2 ||
            active.reduce((sum, item) => sum + item.bytes, total) > 70_000_000 ||
            projectBytes + total > 100_000_000) {
          fail("resource-exhausted", "Photo upload quota reached. You can still send a text report.");
        }
        const expiresAt = timestamp(now + 15 * minute);
        const uploadExpiresAt = timestamp(now + 5 * minute);
        const reportId = db.collection("foundPetReports").doc().id;
        tx.create(ref, {
          state: "reserved", report, reportId, ownerId, petId, fingerprint, petVersion: pet.updateTime,
          expiresAt, uploadExpiresAt, cleanupAt: expiresAt,
          slots: [
            ...sizes.map((size, index) => ({ id: "slot" + index, kind: "photo", size, state: "empty" })),
            ...(videoSize ? [{ id: "slot3", kind: "video", size: videoSize, state: "empty" }] : []),
          ],
        });
        tx.set(quota, { reservations: [...reservations, { at: now, until: expiresAt.toMillis(), bytes: total }] });
        tx.set(day, { bytes: projectBytes + total });
        return { expiresAt: uploadExpiresAt.toMillis() };
      });
    }),

    uploadFoundPetPhoto: onCall(photoOptions, ({ data }) => uploadMedia(data, "photo")),
    uploadFoundPetVideo: onCall(videoOptions, ({ data }) => uploadMedia(data, "video")),

    finalizeFoundPetPhotos: onCall(normalOptions, async ({ data }) => {
      const ref = sessionRef(data);
      return db.runTransaction(async (tx) => {
        const session = checkedDraft(await tx.get(ref));
        if (session.state === "committed") return { success: true, reportId: session.reportId };
        assertOpen(session);
        const { pet, petId, ownerId } = await activePet(tx, session.report, session);
        if (session.slots.some((slot) => slot.state !== "ready")) fail("failed-precondition", "Upload all selected photos first.");
        const now = Date.now();
        const rateRef = db.doc("foundPetReportRateLimits/" + session.report.publicId + "_local-emulator");
        const rate = await tx.get(rateRef);
        const previous = rate.get("windowStart");
        const current = typeof previous === "number" && now - previous < 30 * minute;
        const count = current ? (rate.get("count") ?? 0) : 0;
        if (count >= 3) fail("resource-exhausted", "Too many reports. Please try again later.");
        tx.set(rateRef, { publicId: session.report.publicId, count: count + 1,
          windowStart: current ? previous : now, updatedAt: FieldValue.serverTimestamp() });
        const attachments = session.slots.map(({ id, kind = "photo", bytes, width, height, durationMs }) =>
          ({ id, kind, contentType: mediaType(kind), bytes, width, height, ...(durationMs ? { durationMs } : {}) }));
        const reportRef = db.doc("foundPetReports/" + session.reportId);
        writeFoundPetReport(tx, reportRef, session.report, petId, ownerId, pet, attachments);
        tx.create(db.doc("foundPetReportPhotoBindings/" + session.reportId), { sessionId: ref.id });
        tx.update(ref, { state: "committed", cleanupAt: FieldValue.delete(), report: FieldValue.delete(),
          committedAt: FieldValue.serverTimestamp() });
        return { success: true, reportId: reportRef.id };
      });
    }),

    cancelFoundPetPhotos: onCall(normalOptions, async ({ data }) => {
      await retire(sessionRef(data), "cancelled", (session) => session.state === "reserved" || terminal(session.state));
      return { cancelled: true };
    }),

    readFoundPetPhoto: onCall(photoOptions, (request) => readMedia(request, "photo")),
    readFoundPetVideo: onCall(videoOptions, (request) => readMedia(request, "video")),

    sweepFoundPetPhotos: onCall(normalOptions, async (request) => {
      const account = await currentAccount(request);
      if (account.customClaims?.admin !== true) fail("permission-denied", "Administrator access required.");
      return sweep();
    }),

    cleanupDeletedFoundPetReportPhotos: onDocumentDeleted({ region, document: "foundPetReports/{reportId}", retry: true }, async (event) => {
      const binding = db.doc("foundPetReportPhotoBindings/" + event.params.reportId);
      const sessionId = (await binding.get()).get("sessionId");
      if (!sessionId) return;
      await retire(db.doc(sessions + "/" + sessionId), "deleted", (session) => session.reportId === event.params.reportId);
      await binding.delete();
    }),

    cleanupDeletedPetPhotoDrafts: onDocumentDeleted({ region, document: "pets/{petId}", retry: true }, async (event) => {
      const candidates = await db.collection(sessions).where("petId", "==", event.params.petId).get();
      for (const doc of candidates.docs) await retire(doc.ref, "deleted", (session) => session.state !== "deleted");
    }),

    cleanupLateFoundPetPhoto: onObjectFinalized({ region, retry: true }, async (event) => {
      const { name, bucket: bucketName, generation } = event.data;
      if (bucketName !== bucket.name || !generation) return;
      const match = /^found_report_media\/([A-Za-z0-9-]{10,128})\/([A-Za-z0-9]{20})\/(?:slot[0-2]\.jpg|slot3\.mp4)$/.exec(name ?? "");
      if (!match) return;
      const matches = await db.collection(sessions).where("reportId", "==", match[2]).limit(1).get();
      const draft = matches.docs[0]?.data();
      if (!draft || terminal(draft.state) || (draft.state === "reserved" && draft.expiresAt.toMillis() <= Date.now())) {
        await deleteGeneration(name, generation);
      }
    }),
  };
}

module.exports = { photoEndpoints };
