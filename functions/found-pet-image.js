"use strict";

const sharp = require("sharp");
const { HttpsError } = require("firebase-functions/v2/https");

const maxPhoto = 5_000_000;
const fail = (code, message) => { throw new HttpsError(code, message); };

sharp.cache(false);
sharp.concurrency(1);
sharp.block({ operation: ["VipsForeignLoad"] });
sharp.unblock({ operation: ["VipsForeignLoadJpegBuffer", "VipsForeignLoadPngBuffer", "VipsForeignLoadWebpBuffer"] });
let activeDecodes = 0;

function imageKind(bytes) {
  if (bytes.subarray(0, 3).equals(Buffer.from([255, 216, 255]))) return "jpeg";
  if (bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))) return "png";
  if (bytes.toString("ascii", 0, 4) === "RIFF" && bytes.toString("ascii", 8, 12) === "WEBP") return "webp";
  return null;
}

async function sanitize(bytes) {
  const format = imageKind(bytes);
  if (!format) fail("invalid-argument", "Choose a JPEG, PNG or WebP photo.");
  if (activeDecodes >= 2) fail("unavailable", "Photo processing is busy. Retry in a moment.");
  activeDecodes++;
  try {
    const input = sharp(bytes, {
      failOn: "warning", limitInputPixels: 24_000_000, limitInputChannels: 4,
      sequentialRead: true, ignoreIcc: true,
    });
    const metadata = await input.metadata();
    if (metadata.format !== format || !metadata.width || !metadata.height ||
        metadata.width > 8000 || metadata.height > 8000 || (metadata.pages ?? 1) > 1) {
      throw new Error("Unacceptable image dimensions or format");
    }
    const output = await input.rotate().resize({
      width: 1600, height: 1600, fit: "inside", withoutEnlargement: true,
    }).flatten({ background: "#ffffff" }).jpeg({ quality: 82 }).timeout({ seconds: 8 })
      .toBuffer({ resolveWithObject: true });
    if (output.data.length > maxPhoto) throw new Error("Output exceeds limit");
    return output;
  } catch {
    fail("invalid-argument", "The photo is damaged or exceeds the image limits.");
  } finally {
    activeDecodes--;
  }
}

module.exports = { maxPhoto, sanitizePhoto: sanitize };
