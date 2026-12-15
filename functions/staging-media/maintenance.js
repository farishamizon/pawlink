"use strict";

const { Timestamp } = require("firebase-admin/firestore");
const { onRequest } = require("firebase-functions/v2/https");
const { maxPhoto } = require("../found-pet-image");
const { maxVideo } = require("../found-pet-video");

const options = {
  region: "asia-southeast1", minInstances: 0, maxInstances: 1, concurrency: 1,
  timeoutSeconds: 60, memory: "512MiB",
};
const dayMs = 86_400_000;
const denial = () => Object.assign(new Error("This attachment is unavailable."), { denied: true });
const matches = (value, pattern) => typeof value === "string" && pattern.test(value);
const at = value => Timestamp.fromMillis(value);
const draftPattern = /^[a-f0-9]{64}$/;
const slotPattern = /^slot[0-3]$/;
const liveDraft = state => ["reserved", "queued"].includes(state);

async function removeObject(bucket, path) {
  try {
    const [meta] = await bucket.file(path).getMetadata();
    if (!matches(meta.generation, /^\d+$/)) throw new Error("Invalid cleanup generation.");
    await bucket.file(path, {
      generation: meta.generation,
      preconditionOpts: { ifGenerationMatch: meta.generation },
    }).delete({ ignoreNotFound: true });
  } catch (error) {
    if (Number(error.code) !== 404) throw error;
  }
}

function mediaMaintenance({ db, config, auth, appCheck, rawBucket, approvedBucket }) {
  const { origin, appId, androidAppId, drafts, bindings, quotas, staging } = config;
  const suffix = (staging ? "Staging" : "Production") + "FoundPetMedia";
  async function authorize(reportId, slotId, uid, meter = false) {
    return db.runTransaction(async tx => {
      const [report, binding] = await tx.getAll(db.doc("foundPetReports/" + reportId),
        db.doc(bindings + "/" + reportId));
      const petId = report.get("petId");
      if (report.get("ownerId") !== uid || report.get("deletionStatus") === "deleting" ||
          !matches(petId, /^[A-Za-z0-9-]{10,128}$/)) throw denial();
      const item = report.get("attachments")?.find(attachment => attachment.id === slotId);
      const sessionId = binding.get("sessionId");
      const generation = binding.get("processed")?.find(slot => slot.id === slotId)?.generation;
      if (!item || !matches(sessionId, draftPattern) || !matches(generation, /^\d+$/)) throw denial();
      const [pet, draft] = await tx.getAll(db.doc("pets/" + petId), db.doc(drafts + "/" + sessionId));
      if (pet.get("ownerId") !== uid || pet.get("deletionStatus") === "deleting" ||
          draft.get("state") !== "committed" || draft.get("reportId") !== reportId ||
          draft.get("ownerId") !== uid || draft.get("petId") !== petId) throw denial();
      const video = slotId === "slot3";
      const type = video ? "video/mp4" : "image/jpeg";
      if (item.contentType !== type || !Number.isSafeInteger(item.bytes) ||
          item.bytes < 1 || item.bytes > (video ? maxVideo : maxPhoto)) throw denial();
      if (meter) {
        const date = new Date().toISOString();
        const global = db.doc(quotas + "/download-month-" + date.slice(0, 7));
        const owner = db.doc(quotas + "/download-owner-" + date.slice(0, 10) + "-" + uid);
        const [projectUsage, ownerUsage] = await tx.getAll(global, owner);
        const projectBytes = (projectUsage.get("bytes") ?? 0) + item.bytes;
        const ownerBytes = (ownerUsage.get("bytes") ?? 0) + item.bytes;
        if (projectBytes > 10_000_000_000 || ownerBytes > 100_000_000) {
          throw Object.assign(new Error("The media download quota has been reached."), { quota: true });
        }
        tx.set(global, { bytes: projectBytes });
        tx.set(owner, { bytes: ownerBytes });
      }
      return { path: "approved/" + sessionId + "/" + slotId, generation, bytes: item.bytes, type };
    });
  }

  const read = onRequest(staging ? options : {
    ...options, serviceAccount: config.reader, invoker: "public",
  }, async (req, res) => {
    const suppliedOrigin = req.get("origin");
    if (suppliedOrigin && suppliedOrigin !== origin) { res.status(403).end(); return; }
    if (suppliedOrigin) {
      res.set("Access-Control-Allow-Origin", origin);
      res.set("Vary", "Origin");
    }
    if (req.method === "OPTIONS") {
      res.set("Access-Control-Allow-Methods", "POST");
      res.set("Access-Control-Allow-Headers", "Authorization, Content-Type, X-Firebase-AppCheck");
      res.status(204).end();
      return;
    }
    const { reportId, attachmentId } = req.body ?? {};
    if (req.method !== "POST" || !matches(reportId, /^[A-Za-z0-9]{20}$/) || !matches(attachmentId, slotPattern)) {
      res.status(400).end();
      return;
    }
    const bearer = /^Bearer (\S+)$/.exec(req.get("authorization") ?? "")?.[1];
    const attestation = req.get("X-Firebase-AppCheck");
    if (!bearer || !attestation) { res.status(401).end(); return; }
    let uid;
    try {
      const [claims, app] = await Promise.all([auth.verifyIdToken(bearer, true), appCheck.verifyToken(attestation)]);
      const androidAllowed = androidAppId && app.appId === androidAppId;
      if (app.appId !== appId && !androidAllowed) throw denial();
      uid = claims.uid;
    } catch {
      res.status(403).end();
      return;
    }
    try {
      const record = await authorize(reportId, attachmentId, uid, true);
      const file = approvedBucket.file(record.path, { generation: record.generation });
      const [meta] = await file.getMetadata();
      if (meta.generation !== record.generation || Number(meta.size) !== record.bytes ||
          meta.contentType !== record.type) throw denial();
      const [data] = await file.download();
      const current = await authorize(reportId, attachmentId, uid);
      if (current.generation !== record.generation || current.path !== record.path || data.length !== record.bytes) throw denial();
      res.set({ "Cache-Control": "private, no-store", "Content-Type": record.type,
        "Content-Length": String(data.length), "X-Content-Type-Options": "nosniff" }).status(200).end(data);
    } catch (error) {
      res.status(error.quota ? 429 : error.denied || Number(error.code) === 404 ? 403 : 503).end();
    }
  });

  async function claimCleanup(doc) {
    return db.runTransaction(async tx => {
      const now = Date.now();
      const draft = (await tx.get(doc)).data();
      if (!draft?.cleanupAt || draft.cleanupAt.toMillis() > now) return null;
      if (liveDraft(draft.state)) {
        if (draft.expiresAt.toMillis() > now) return null;
        tx.update(doc, { state: "expired", cleanupAt: at(now + 180000) });
        return null;
      }
      if (draft.state !== "committed") return { slots: draft.slots, retainApproved: false };
      const [report, pet] = await tx.getAll(db.doc("foundPetReports/" + draft.reportId), db.doc("pets/" + draft.petId));
      if (!report.exists || report.get("ownerId") !== draft.ownerId || pet.get("ownerId") !== draft.ownerId ||
          pet.get("deletionStatus") === "deleting" || report.get("deletionStatus") === "deleting") {
        tx.update(doc, { state: "deleted", cleanupAt: at(now) });
        return { slots: draft.slots, retainApproved: false };
      }
      return { slots: draft.slots, retainApproved: true };
    });
  }

  // Deploy with a private Scheduler invoker and no media-reader identity.
  const sweep = onRequest(staging ? options : {
    ...options, serviceAccount: config.sweeper, invoker: config.sweepCaller,
  }, async (req, res) => {
    if (req.method !== "POST") { res.status(405).end(); return; }
    try {
      const now = Date.now();
      const expired = await db.collection(drafts)
        .where("cleanupAt", "<=", at(now)).limit(12).get();
      for (const doc of expired.docs) {
        if (!matches(doc.id, draftPattern)) continue;
        const claim = await claimCleanup(doc.ref);
        if (!claim) continue;
        for (const slot of claim.slots) {
          if (!matches(slot.id, slotPattern)) throw new Error("Invalid cleanup slot.");
          await removeObject(rawBucket, "incoming/" + doc.id + "/" + slot.id);
          if (!claim.retainApproved) await removeObject(approvedBucket, "approved/" + doc.id + "/" + slot.id);
        }
        await doc.ref.update({ cleanupAt: at(now + (claim.retainApproved ? 3600000 : dayMs)) });
      }
      res.status(204).end();
    } catch {
      res.status(503).end();
    }
  });

  return { ["read" + suffix]: read, ["sweep" + suffix]: sweep };
}

module.exports = { mediaMaintenance };
