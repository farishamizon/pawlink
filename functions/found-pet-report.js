"use strict";

const { FieldValue } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");

function writeFoundPetReport(tx, reportRef, report, petId, ownerId, petSnap, attachments) {
  tx.create(reportRef, {
    ...report, petId, ownerId, status: "pending",
    createdAt: FieldValue.serverTimestamp(),
    ...(attachments ? { attachments } : {}),
  });
  const petName = petSnap.get("name") || petSnap.get("petName") || "your pet";
  tx.create(reportRef.firestore.collection("notifications").doc(`found_report_${reportRef.id}`), {
    userId: ownerId,
    petId,
    reportId: reportRef.id,
    type: "Activity",
    action: "FOUND_PET_REPORT_SUBMITTED",
    title: "New Found Pet Report",
    message: `Someone has submitted a found pet report for ${petName}. Check your pet's reports for more details.`,
    isRead: false,
    createdAt: FieldValue.serverTimestamp(),
  });
}

function parseFoundPetReport(data) {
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

  return { publicId, finderName, finderPhone, locationDescription,
    latitude: hasLatitude ? latitude : null, longitude: hasLatitude ? longitude : null, message };
}

module.exports = { parseFoundPetReport, writeFoundPetReport };
