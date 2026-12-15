"use strict";

const { createHash } = require("node:crypto");
const { maxPhoto } = require("../found-pet-image");
const { maxVideo } = require("../found-pet-video");

const unavailable = message => Object.assign(new Error(message), { retryable: true });
const rejected = message => Object.assign(new Error(message), { rejected: true });
const validGeneration = generation => typeof generation === "string" && /^\d+$/.test(generation);

async function capped(stream, maximum, expected) {
  const chunks = [];
  let count = 0;
  for await (const chunk of stream) {
    count += chunk.length;
    if (count > maximum || (expected !== undefined && count > expected)) {
      throw rejected("Media exceeded its recorded size.");
    }
    chunks.push(Buffer.from(chunk));
  }
  if (count === 0 || (expected !== undefined && count !== expected)) {
    throw rejected("Media did not match its recorded size.");
  }
  return Buffer.concat(chunks, count);
}

async function identifyDecoder(decoder) {
  const path = "http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/identity";
  const reply = await fetch(path + "?audience=" + encodeURIComponent(decoder), {
    headers: { "Metadata-Flavor": "Google" }, redirect: "error", signal: AbortSignal.timeout(2500),
  });
  if (!reply.ok || reply.headers.get("metadata-flavor") !== "Google") {
    throw unavailable("Private decoder identity is unavailable.");
  }
  return reply.text();
}

async function normalization(decoder, slot, bytes) {
  const max = slot.kind === "video" ? maxVideo : maxPhoto;
  const expectedType = slot.kind === "video" ? "video/mp4" : "image/jpeg";
  const token = await identifyDecoder(decoder);
  const response = await fetch(decoder + (slot.kind === "video" ? "/video" : "/photo"), {
    method: "POST", body: bytes, redirect: "error",
    headers: { Authorization: "Bearer " + token, "Content-Type": "application/octet-stream" },
    signal: AbortSignal.timeout(slot.kind === "video" ? 90000 : 15000),
  });
  if (response.status === 400 || response.status === 422) {
    await response.body?.cancel();
    throw rejected("The selected attachment failed media validation.");
  }
  if (!response.ok || response.headers.get("content-type") !== expectedType || !response.body) {
    await response.body?.cancel();
    throw unavailable("The private media decoder is unavailable.");
  }
  const size = Number(response.headers.get("content-length"));
  const width = Number(response.headers.get("x-media-width"));
  const height = Number(response.headers.get("x-media-height"));
  const durationMs = Number(response.headers.get("x-media-duration-ms"));
  if (!Number.isSafeInteger(size) || size < 1 || size > max ||
      ![width, height].every(value => Number.isSafeInteger(value) && value > 0 &&
        value <= (slot.kind === "video" ? 1280 : 1600)) ||
      (slot.kind === "video" && (!Number.isSafeInteger(durationMs) || durationMs < 1 || durationMs > 30000))) {
    await response.body.cancel();
    throw unavailable("The private decoder returned invalid metadata.");
  }
  return { data: await capped(response.body, max, size), width, height, durationMs, contentType: expectedType };
}

function createStagingMediaTransport({ config, rawBucket, approvedBucket }) {
  if (rawBucket.name !== config.rawBucket || approvedBucket.name !== config.approvedBucket) {
    throw new Error("Unexpected evidence storage buckets.");
  }
  const incoming = (id, slot) => "incoming/" + id + "/" + slot;
  const approved = (id, slot) => "approved/" + id + "/" + slot;

  async function processSlot(id, slot) {
    if (!/^[a-f0-9]{64}$/.test(id) || !/^slot[0-3]$/.test(slot.id) ||
        slot.kind !== (slot.id === "slot3" ? "video" : "photo")) {
      throw rejected("Invalid staging media reference.");
    }
    const source = incoming(id, slot.id);
    const [meta] = await rawBucket.file(source).getMetadata();
    if (!validGeneration(meta.generation) || Number(meta.size) !== slot.size || meta.contentType !== slot.contentType) {
      throw rejected("The attachment does not match its reservation.");
    }
    const max = slot.kind === "video" ? maxVideo : maxPhoto;
    const original = await capped(rawBucket.file(source, { generation: meta.generation }).createReadStream(), max, slot.size);
    const result = await normalization(config.decoderUrl, slot, original);
    const target = approvedBucket.file(approved(id, slot.id));
    const digest = createHash("sha256").update(result.data).digest("hex");
    await target.save(result.data, {
      resumable: false, preconditionOpts: { ifGenerationMatch: 0 },
      metadata: {
        contentType: result.contentType, cacheControl: "private, no-store",
        metadata: {
          digest, rawGeneration: meta.generation, width: String(result.width),
          height: String(result.height), durationMs: String(result.durationMs),
        },
      },
    }).catch(error => { if (Number(error.code) !== 412) throw error; });
    const [stored] = await target.getMetadata();
    if (!validGeneration(stored.generation) || stored.metadata?.rawGeneration !== meta.generation ||
        stored.metadata?.digest !== digest || Number(stored.size) !== result.data.length ||
        stored.contentType !== result.contentType) throw rejected("Previously processed media did not match.");
    return {
      id: slot.id, generation: stored.generation, bytes: result.data.length,
      width: result.width, height: result.height,
      ...(slot.kind === "video" && { durationMs: result.durationMs }),
    };
  }

  return { processSlot };
}

module.exports = { createStagingMediaTransport };
