"use strict";

const { FieldValue, Timestamp } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");

const types = new Set(["Vaccination", "Vet Appointment", "Medication", "Deworming", "Grooming", "Other"]);
const minutes = { atEvent: 0, before15: 15, before30: 30, before60: 60, beforeDay: 1440 };

function clean(value, maximum, required = false) {
  if (typeof value !== "string" || value.trim().length > maximum || (required && !value.trim())) {
    throw new HttpsError("invalid-argument", "Check the reminder details.");
  }
  return value.trim();
}

function parseReminderSchedule(data, now = Date.now(), previousNotificationMs) {
  const { type, preference, eventMs, customMs } = data;
  if (!types.has(type) || typeof preference !== "string" || !Number.isSafeInteger(eventMs) ||
      eventMs <= now || eventMs > Date.UTC(2101, 0, 1)) {
    throw new HttpsError("invalid-argument", "Choose a reminder type and a future event time.");
  }
  const notificationMs = preference === "custom" ? customMs :
    Object.hasOwn(minutes, preference) ? eventMs - minutes[preference] * 60_000 : NaN;
  if (!Number.isSafeInteger(notificationMs) ||
      (notificationMs <= now && notificationMs !== previousNotificationMs) || notificationMs > eventMs) {
    throw new HttpsError("invalid-argument", "Choose a future notification time at or before the event.");
  }
  return {
    type, title: clean(data.title, 120, true), notes: clean(data.notes ?? "", 1000),
    details: clean(data.details ?? "", 300),
    clinic: ["Vaccination", "Vet Appointment"].includes(type) ? clean(data.clinic ?? "", 160) : "",
    eventDateTime: Timestamp.fromMillis(eventMs),
    reminderDateTime: Timestamp.fromMillis(notificationMs),
    notificationPreference: preference,
  };
}

function reminderNotificationId(id, revision = 0) {
  return revision > 0 ? `reminderRevision_${id}_v${revision}` : `reminder_${id}`;
}

function linkedSchedule(reminder, id) {
  if (reminder.sourceType === "appointment" && reminder.sourceSlot === "appointment") {
    return ["appointments", reminder.sourceId, "appointmentDate"];
  }
  if (reminder.sourceType === "vaccination" && reminder.sourceSlot === "scheduled") {
    return ["vaccinations", reminder.sourceId, "vaccinationDate"];
  }
  if (reminder.sourceType || reminder.sourceSlot) return null;
  const appointment = /^appointment_([^/]+)$/.exec(id);
  const vaccination = /^vaccination_([^/]+)_scheduled$/.exec(id);
  if (appointment && reminder.type === "Vet Appointment") return ["appointments", appointment[1], "appointmentDate"];
  if (vaccination && reminder.type === "Vaccination") return ["vaccinations", vaccination[1], "vaccinationDate"];
  return null;
}

async function saveReminderSchedule(db, uid, data, now = Date.now()) {
  if (!uid) throw new HttpsError("unauthenticated", "Sign in to save a reminder.");
  const { reminderId, petId, expectedVersion } = data;
  const validId = (value) => typeof value === "string" && /^[A-Za-z0-9_-]{1,180}$/.test(value);
  if (!validId(reminderId) || !validId(petId) ||
      (expectedVersion != null && (!Number.isSafeInteger(expectedVersion) || expectedVersion < 0))) {
    throw new HttpsError("invalid-argument", "Invalid reminder reference.");
  }
  const ref = db.collection("reminders").doc(reminderId);
  const pet = db.collection("pets").doc(petId);
  return db.runTransaction(async (tx) => {
    const [current, petSnapshot] = await tx.getAll(ref, pet);
    if (petSnapshot.get("ownerId") !== uid || petSnapshot.get("deletionStatus") === "deleting") {
      throw new HttpsError("permission-denied", "This pet is unavailable.");
    }
    const previous = current.data();
    if (!previous) {
      if (expectedVersion != null) throw new HttpsError("not-found", "This reminder no longer exists.");
      const fields = parseReminderSchedule(data, now);
      tx.create(ref, {
        ...fields, ownerId: uid, petId, petName: petSnapshot.get("name") ?? "Pet",
        status: "upcoming", scheduleVersion: 1, notificationRevision: 0,
        createdAt: FieldValue.serverTimestamp(),
      });
      return { reminderId, notificationRearmed: false };
    }
    if (previous.ownerId !== uid || previous.petId !== petId) {
      throw new HttpsError("permission-denied", "This reminder is unavailable.");
    }
    if (previous.status !== "upcoming") throw new HttpsError("failed-precondition", "Only active reminders can be edited.");
    const previousTime = previous.reminderDateTime instanceof Timestamp ? previous.reminderDateTime.toMillis() : undefined;
    const fields = parseReminderSchedule(data, now, previousTime);
    const sameSchedule = Object.entries(fields).every(([key, value]) =>
      value instanceof Timestamp ? previous[key] instanceof Timestamp && value.isEqual(previous[key]) : value === previous[key]);
    if (sameSchedule) return { reminderId, notificationRearmed: false };
    if (expectedVersion == null || expectedVersion !== (previous.scheduleVersion ?? 0)) {
      throw new HttpsError("aborted", "This reminder changed. Reopen it and try again.");
    }
    const link = linkedSchedule(previous, reminderId);
    if (previous.type !== fields.type) {
      const history = await tx.getAll(
        pet.collection("appointments").doc("history_" + reminderId),
        pet.collection("vaccinations").doc("history_" + reminderId),
      );
      if (link || previous.sourceType || history.some((record) => record.exists)) {
        throw new HttpsError("failed-precondition", "The type of a reminder linked to health history cannot be changed.");
      }
    }
    let revision = previous.notificationRevision ?? 0;
    let notificationRearmed = false;
    if (!(previous.reminderDateTime instanceof Timestamp) || !fields.reminderDateTime.isEqual(previous.reminderDateTime)) {
      const alert = db.collection("notifications").doc(reminderNotificationId(reminderId, revision));
      if ((await tx.get(alert)).exists) {
        revision++;
        notificationRearmed = true;
      }
    }
    const linkedRef = link ? pet.collection(link[0]).doc(link[1]) : null;
    const linked = linkedRef ? await tx.get(linkedRef) : null;
    if (linked?.get("status") === "Scheduled") {
      tx.update(linkedRef, { [link[2]]: fields.eventDateTime, clinic: fields.clinic, notes: fields.notes,
        [link[0] === "vaccinations" ? "vaccineName" : "appointmentType"]:
          fields.title.replace(/^(Vaccination|Vet Appointment) - /, "") });
    }
    tx.update(ref, { ...fields, scheduleVersion: expectedVersion + 1, notificationRevision: revision });
    return { reminderId, notificationRearmed };
  });
}

module.exports = { parseReminderSchedule, reminderNotificationId, saveReminderSchedule };
