# Reminder workflow on demo-pawlink

The Add Reminder form supports Vaccination, Vet Appointment, Medication,
Deworming, Grooming and Other. All six stay on one screen. Vaccination and
Vet Appointment have a clinic field, and each type has a task-specific
details label. Creating an upcoming reminder does not create a medical record.

## Timing and compatibility

| Field | Purpose |
| --- | --- |
| `eventDateTime` | Scheduled event instant. Used for sorting, the calendar label, overdue status and clinical prefill. |
| `reminderDateTime` | Notification due instant. Retained as the indexed field consumed by the reminder worker. |
| `notificationPreference` | At the event, 15 or 30 minutes early, one hour early, 24 hours early, or custom. |
| `scheduleVersion` | Optimistic concurrency for edits. |
| `notificationRevision` | Delivery revision. Starts at zero and advances only when an already-delivered notification is rescheduled. |
| `clinic`, `details` | Structured clinic and type-specific notes. The existing `notes` field remains available. |

Legacy reminders without `eventDateTime` use `reminderDateTime` for both
purposes until edited. No backfill is required. The form shows the user's local
time and UTC offset. Both instants are stored as Firestore timestamps, and preset
offsets are elapsed time. A new or changed notification must be in the future
and no later than the event. Editing other fields can retain an unchanged past
notification. The form rejects nonexistent local times at DST transitions.

The one-minute cadence and inclusive 15-minute catch-up query are unchanged.
The existing collection composite on `status ASC, reminderDateTime ASC`
supports the same query. The first delivery retains the deterministic
`reminder_{id}` Alert ID. Changing a due time before any delivery moves that
pending notification. Changing the due time after delivery schedules one new
Alert with the deterministic ID `reminderRevision_{id}_v{revision}`. An
identical retry does not advance the revision. Concurrent worker invocations
create at most one Alert per revision. Completing and cancelling suppress
pending deliveries. Reopening keeps the previous delivery receipt.
Delivery does not change event status. Existing Alerts remain in history.

New schedules are written by an owner-checked callable that also verifies the
pet is active. Firestore rules protect timing and revision fields from direct
client writes. Owners can complete or cancel the task. Cancellation is
terminal and preserves the record and any linked care.

Completing a vaccination or visit offers an optional prefilled completed care
record. A scheduled linked record is updated in place. Standalone reminders
use the stable `history_{reminderId}` record key. A next-dose task creates a
separate record rather than overwriting the prior dose. The optional next-dose
reminder in the completion form now asks for a time and retains the existing
linked schedule when prefilled. A separated schedule is edited from Reminders,
so legacy clinical forms do not overwrite it.

Release sequencing is separate from this local work. Enable the client only
after the corresponding callable, worker and rules are available in the
target environment. Older clients still display the indexed notification
field as the event time for newly separated reminders, so compare supported
client versions before enabling the workflow. No production index, function,
rule or artifact was deployed for this change.

## Demo

### User-confirmed manual creation checks

- Vaccination and Vet Appointment stayed in the unified Add Reminder form.
- The event and notification displayed separate, correct timestamps.
- The 15 minutes before and 1 day before preferences calculated correctly.
- Manual verification of automatic delivery for the new workflow and the
  remaining acceptance checks are pending the updated Android APK.

1. Run the isolated emulator suite and `node scripts/seed-local-firebase.cjs`.
   Open [Flutter Web](http://127.0.0.1:7357/) with
   `USE_FIREBASE_EMULATORS=true`, then sign in as
   `owner@pawlink.example.test` using the synthetic demo password.
2. Go to **Reminders → Add Reminder**. Choose a pet and a type. For a quick
   notification test, set an event at least 30 minutes ahead and a custom
   notification a few minutes ahead. Review the two displayed timestamps,
   then save. Edit or cancel from the reminder's menu.
3. For a vaccination or appointment, mark it completed and choose whether
   to add the prefilled Health Record. Open Health Records to verify there
   is one completed record. Cancelling an upcoming reminder keeps its
   existing linked care entry.
4. The emulator does not automatically run Cloud Scheduler in the standard
   local setup. To process due reminders once, use the authenticated
   administrator-only callable below. Run it before and after the selected
   notification time, then again within 15 minutes to check deduplication.
   The task remains Upcoming until its event time or an explicit status change.

```powershell
$login = Invoke-RestMethod -Method Post -ContentType 'application/json' `
  -Uri 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo' `
  -Body '{"email":"admin@pawlink.example.test","password":"PawLink-demo-only-7357","returnSecureToken":true}'
Invoke-RestMethod -Method Post -ContentType 'application/json' `
  -Uri 'http://127.0.0.1:5001/demo-pawlink/asia-southeast1/runLocalReminderNotifications' `
  -Headers @{ Authorization = "Bearer $($login.idToken)" } -Body '{"data":{}}'
```

The worker and rules regression commands are
`node test/security/reminder-notifications.mjs` and
`node test/security/care-history-rules.mjs`.
