const { FieldValue, Timestamp } = require("firebase-admin/firestore");
const { reminderNotificationId } = require("./reminder-schedule");

const CATCH_UP_MINUTES = 15;

async function processDueReminderNotifications(db, now = Timestamp.now()) {
  // Both bounds are absolute Firestore timestamps. Only job cadence uses MYT.
  const windowStart = new Timestamp(
    now.seconds - CATCH_UP_MINUTES * 60,
    now.nanoseconds
  );

  let lastDoc = null;
  let created = 0;
  let skipped = 0;

  while (true) {
    let query = db
      .collection("reminders")
      .where("status", "==", "upcoming")
      .where("reminderDateTime", ">=", windowStart)
      .where("reminderDateTime", "<=", now)
      .orderBy("reminderDateTime")
      .limit(100);

    if (lastDoc) {
      query = query.startAfter(lastDoc);
    }

    const snapshot = await query.get();

    if (snapshot.empty) break;

    for (const reminderDoc of snapshot.docs) {
      const reminder = reminderDoc.data();

      const ownerId = reminder.ownerId;
      const petId = reminder.petId;

      if (
        typeof ownerId !== "string" ||
        !ownerId ||
        typeof petId !== "string" ||
        !petId
      ) {
        skipped++;
        continue;
      }

      const petRef = db.collection("pets").doc(petId);

      const result = await db.runTransaction(async (tx) => {
        const [currentReminder, petSnap] = await Promise.all([
          tx.get(reminderDoc.ref),
          tx.get(petRef),
        ]);
        if (!currentReminder.exists) return false;
        if (!petSnap.exists) return false;

        const current = currentReminder.data();
        const dueAt = current.reminderDateTime;

        if (
          current.status !== "upcoming" ||
          current.ownerId !== ownerId ||
          current.petId !== petId ||
          !(dueAt instanceof Timestamp) ||
          dueAt < windowStart ||
          dueAt > now ||
          petSnap.get("ownerId") !== ownerId ||
          petSnap.get("deletionStatus") === "deleting"
        ) {
          return false;
        }

        const type = current.type;
        const petName = current.petName || "Your pet";
        const title = current.title || "Pet care";

        const isVaccination = type === "Vaccination";
        const isAppointment = type === "Vet Appointment";

        const eventAt = current.eventDateTime instanceof Timestamp ? current.eventDateTime : dueAt;
        const message = eventAt > now
          ? `${petName} has an upcoming event: ${title}.`
          : isVaccination
          ? `${petName} has a vaccination reminder due: ${title}.`
          : isAppointment
            ? `${petName} has a vet appointment reminder due: ${title}.`
            : `${petName} has a care reminder due: ${title}.`;

        const notificationRef = db.collection("notifications")
          .doc(reminderNotificationId(reminderDoc.id, current.notificationRevision));
        if ((await tx.get(notificationRef)).exists) return false;
        tx.create(notificationRef, {
          userId: ownerId,
          petId,
          reminderId: reminderDoc.id,
          type: "Reminders",
          title: isVaccination
            ? "Vaccination Reminder"
            : isAppointment
              ? "Vet Appointment Reminder"
              : "Pet Care Reminder",
          message,
          isRead: false,
          createdAt: FieldValue.serverTimestamp(),
          reminderDateTime: dueAt,
          eventDateTime: eventAt,
        });

        return true;
      });

      if (result) {
        created++;
      } else {
        skipped++;
      }
    }

    lastDoc = snapshot.docs[snapshot.docs.length - 1];

    if (snapshot.size < 100) break;
  }

  return { created, skipped };
}

module.exports = { processDueReminderNotifications };
