"use strict";

const { createHash } = require("node:crypto");
const { maxPhoto } = require("../found-pet-image");
const { maxVideo } = require("../found-pet-video");

const metadata = "http://metadata.google.internal/computeMetadata/v1/";
const hostname = "storage.googleapis.com";
const photoTypes = new Set(["image/jpeg", "image/png", "image/webp"]);
const videoTypes = new Set(["video/mp4", "video/quicktime", "video/webm"]);

async function metadataValue(path, format = "text") {
  const reply = await fetch(metadata + path, {
    headers: { "Metadata-Flavor": "Google" },
    redirect: "error",
    signal: AbortSignal.timeout(2500),
  });
  if (!reply.ok || reply.headers.get("metadata-flavor") !== "Google") {
    throw new Error("Staging workload metadata is unavailable.");
  }
  return format === "json" ? reply.json() : (await reply.text()).trim();
}

async function sign(config, message) {
  const [projectId, identity] = await Promise.all([
    metadataValue("project/project-id"),
    metadataValue("instance/service-accounts/default/email"),
  ]);
  if (projectId !== config.projectId || identity !== config.reservation) {
    throw new Error("Unexpected upload signing runtime.");
  }
  const token = await metadataValue("instance/service-accounts/default/token", "json");
  if (typeof token.access_token !== "string") throw new Error("Staging workload credentials are unavailable.");
  const reply = await fetch("https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/" + config.signer + ":signBlob", {
    method: "POST",
    headers: { Authorization: "Bearer " + token.access_token, "Content-Type": "application/json" },
    body: JSON.stringify({ payload: Buffer.from(message).toString("base64") }),
    redirect: "error",
    signal: AbortSignal.timeout(5000),
  });
  if (!reply.ok) throw new Error("Staging upload capability signing failed.");
  const { signedBlob } = await reply.json();
  const bytes = Buffer.from(signedBlob, "base64");
  if (bytes.length < 256 || bytes.length > 1024) throw new Error("Invalid upload signature.");
  return bytes.toString("hex");
}

function describeReservation({ sessionId, slotId, size, contentType, uploadExpiresAt }, now) {
  const video = slotId === "slot3";
  if (typeof sessionId !== "string" || !/^[a-f0-9]{64}$/.test(sessionId) ||
      typeof slotId !== "string" || !/^slot[0-3]$/.test(slotId) ||
      !Number.isSafeInteger(size) || size < 1 || size > (video ? maxVideo : maxPhoto) ||
      !(video ? videoTypes : photoTypes).has(contentType) ||
      !Number.isSafeInteger(uploadExpiresAt)) {
    throw new TypeError("Invalid staging upload reservation.");
  }
  const seconds = Math.min(300, Math.floor((uploadExpiresAt - now) / 1000));
  if (seconds < 1) throw new Error("The staging upload reservation expired.");
  return { path: "incoming/" + sessionId + "/" + slotId, seconds, contentType, size };
}

// Invoke only after the caller has atomically persisted and authorized the reservation.
async function issueStagingUploadGrant(config, reservation) {
  const now = Date.now();
  const { path, seconds, contentType, size } = describeReservation(reservation, now);
  const object = "/" + config.rawBucket + "/" + path;
  const stamp = new Date(now).toISOString().replace(/[:-]/g, "").replace(/\.\d{3}Z$/, "Z");
  const scope = stamp.slice(0, 8) + "/auto/storage/goog4_request";
  const headers = {
    "content-type": contentType,
    "x-goog-content-length-range": size + "," + size,
    "x-goog-if-generation-match": "0",
  };
  const signed = { ...headers, host: hostname };
  const names = Object.keys(signed).sort();
  const canonicalHeaders = names.map(name => name + ":" + signed[name] + "\n").join("");
  const signedNames = names.join(";");
  const encodedQuery = Object.entries({
    "X-Goog-Algorithm": "GOOG4-RSA-SHA256",
    "X-Goog-Credential": config.signer + "/" + scope,
    "X-Goog-Date": stamp,
    "X-Goog-Expires": String(seconds),
    "X-Goog-SignedHeaders": signedNames,
  }).map(([name, value]) => name + "=" + encodeURIComponent(value)).join("&");
  const canonical = ["PUT", object, encodedQuery, canonicalHeaders, signedNames, "UNSIGNED-PAYLOAD"].join("\n");
  const digest = createHash("sha256").update(canonical).digest("hex");
  const signature = await sign(config, ["GOOG4-RSA-SHA256", stamp, scope, digest].join("\n"));
  const expiresAt = Math.floor(now / 1000) * 1000 + seconds * 1000;
  if (expiresAt <= Date.now()) throw new Error("The staging upload reservation expired.");
  return {
    path, headers, expiresAt,
    url: "https://" + hostname + object + "?" + encodedQuery + "&X-Goog-Signature=" + signature,
  };
}

module.exports = { issueStagingUploadGrant };
