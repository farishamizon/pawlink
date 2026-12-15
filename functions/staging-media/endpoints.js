"use strict";

const { Timestamp } = require("firebase-admin/firestore");
const { HttpsError, onCall, onRequest } = require("firebase-functions/v2/https");
const { createMediaLedger, canPublish } = require("./ledger");
const { createStagingMediaTransport } = require("./cloud-transport");
const { issueStagingUploadGrant } = require("./signed-upload");
const { mediaMaintenance } = require("./maintenance");

const common = { region: "asia-southeast1", minInstances: 0, maxInstances: 1 };
const callerOptions = { ...common, enforceAppCheck: true, concurrency: 4, timeoutSeconds: 30 };

async function enqueue({ processorUrl, queueName, queueCaller }, credential, sessionId) {
  const token = await credential.getAccessToken();
  const reply = await fetch("https://cloudtasks.googleapis.com/v2/" + queueName + "/tasks", {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(5000),
    headers: { authorization: "Bearer " + token.access_token, "content-type": "application/json" },
    body: JSON.stringify({
      task: {
        name: queueName + "/tasks/report-" + sessionId,
        dispatchDeadline: "180s",
        httpRequest: {
          httpMethod: "POST", url: processorUrl, headers: { "Content-Type": "application/json" },
          body: Buffer.from(JSON.stringify({ sessionId })).toString("base64"),
          oidcToken: { serviceAccountEmail: queueCaller, audience: processorUrl },
        },
      },
    }),
  });
  await reply.body?.cancel();
  if (!reply.ok && reply.status !== 409) throw new HttpsError("unavailable", "Could not queue media processing. Retry this draft.");
}

function mediaEndpoints(dependencies) {
  const { db, config, credential, rawBucket, approvedBucket } = dependencies;
  const ledger = createMediaLedger(dependencies);
  const transport = createStagingMediaTransport({ config, rawBucket, approvedBucket });
  const suffix = (config.staging ? "Staging" : "Production") + "FoundPetMedia";
  const reservationOptions = config.staging ? callerOptions : {
    ...callerOptions, serviceAccount: config.reservation, invoker: "public",
  };

  return {
    ...mediaMaintenance(dependencies),
    ["reserve" + suffix]: onCall(reservationOptions, async request => {
      const reserved = await ledger.reserve(request);
      if (reserved.committedReportId || reserved.processing) return reserved;
      const grants = await Promise.all(reserved.slots.map(slot => issueStagingUploadGrant(config, {
        sessionId: reserved.sessionId, slotId: slot.id, size: slot.size,
        contentType: slot.contentType, uploadExpiresAt: reserved.uploadExpiresAt,
      })));
      return { uploads: grants.map((grant, index) => ({ id: reserved.slots[index].id, ...grant })) };
    }),

    ["finalize" + suffix]: onCall(reservationOptions, async request => {
      const result = await ledger.queue(request);
      if (result.committedReportId) return { success: true, reportId: result.committedReportId };
      await enqueue(config, credential, result.sessionId);
      return { processing: true };
    }),

    ["cancel" + suffix]: onCall(reservationOptions, request => ledger.cancel(request)),
    ["status" + suffix]: onCall(reservationOptions, request => ledger.status(request)),

    // This worker must be deployed without a public invoker. Cloud Run verifies
    // the Cloud Tasks caller identity before passing a request to this handler.
    ["process" + suffix]: onRequest({
      ...common, concurrency: 1, timeoutSeconds: 180, memory: "512MiB",
      ...(!config.staging && { serviceAccount: config.processor, invoker: config.queueCaller }),
    }, async (req, res) => {
      const id = req.body?.sessionId;
      if (req.method !== "POST" || typeof id !== "string" || !/^[a-f0-9]{64}$/.test(id) ||
          req.get("X-CloudTasks-QueueName") !== "pawlink-media" ||
          req.get("X-CloudTasks-TaskName") !== "report-" + id) {
        res.status(400).end();
        return;
      }
      const doc = db.doc(config.drafts + "/" + id);
      const settings = db.doc(config.control);
      try {
        const [snapshot, controls] = await db.getAll(doc, settings);
        const draft = snapshot.data();
        if (draft?.state !== "queued") { res.status(204).end(); return; }
        if (!canPublish(config, controls, draft) || draft.expiresAt.toMillis() <= Date.now()) {
          throw new HttpsError("failed-precondition", "The draft is closed.");
        }
        const processed = [];
        for (const slot of draft.slots) processed.push(await transport.processSlot(id, slot));
        await ledger.publish(id, processed);
        res.status(204).end();
      } catch (error) {
        if (!error.rejected && !["failed-precondition", "resource-exhausted"].includes(error.code)) {
          res.status(503).end();
          return;
        }
        try {
          await db.runTransaction(async tx => {
            const current = await tx.get(doc);
            if (current.get("state") !== "queued") return;
            const safeAfter = Math.max(Date.now() + 180000, current.get("uploadExpiresAt").toMillis());
            tx.update(doc, { state: "rejected", cleanupAt: Timestamp.fromMillis(safeAfter) });
          });
          res.status(204).end();
        } catch {
          res.status(503).end();
        }
      }
    }),
  };
}

module.exports = { mediaEndpoints };
