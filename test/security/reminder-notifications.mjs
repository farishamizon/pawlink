import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const projectId = 'demo-pawlink'
const host = '127.0.0.1:8080'
for (const key of ['GCLOUD_PROJECT', 'GOOGLE_CLOUD_PROJECT', 'GCP_PROJECT']) {
  assert([undefined, projectId].includes(process.env[key]), 'Unexpected ' + key)
}
for (const key of [
  'FIREBASE_CONFIG', 'GOOGLE_APPLICATION_CREDENTIALS', 'FIREBASE_TOKEN',
  'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'GRPC_PROXY',
  'http_proxy', 'https_proxy', 'all_proxy', 'grpc_proxy',
  'NODE_USE_ENV_PROXY', 'NODE_OPTIONS',
]) {
  assert(!process.env[key], 'Unset ' + key)
}
assert([undefined, host].includes(process.env.FIRESTORE_EMULATOR_HOST))
const hubOrigin = 'http://127.0.0.1:4400'
const getHub = async (path) => {
  const r = await fetch(hubOrigin + path, {
    redirect: 'error', signal: AbortSignal.timeout(5000),
  })
  assert.equal(r.status, 200)
  return r.json()
}
const locator = JSON.parse(await readFile(join(tmpdir(), 'hub-' + projectId + '.json'), 'utf8'))
const hub = await getHub('/')
assert(locator.origins?.includes(hubOrigin))
assert.equal(hub.pid, locator.pid)
assert.deepEqual(hub.origins, locator.origins)
assert.equal(hub.version, locator.version)
const emulators = await getHub('/emulators')
assert.equal(emulators.firestore?.host, '127.0.0.1')
assert.equal(emulators.firestore?.port, 8080)
process.env.FIRESTORE_EMULATOR_HOST = host

const require = createRequire(new URL('../../functions/package.json', import.meta.url))
const { initializeApp, deleteApp } = require('firebase-admin/app')
const { getFirestore, Timestamp } = require('firebase-admin/firestore')
const { processDueReminderNotifications } = require('./reminder-notifications')
const { parseReminderSchedule, saveReminderSchedule, reminderNotificationId } = require('./reminder-schedule')
const app = initializeApp({ projectId })
const databaseId = 'reminder-test-' + randomUUID().slice(0, 12)
// A separate emulator database keeps the worker away from existing reminders
// and keeps the default-database FCM trigger from seeing test notifications.
const db = getFirestore(app, databaseId)
const now = Timestamp.fromDate(new Date('2026-12-03T09:09:00+08:00'))
const time = (minutes) => Timestamp.fromMillis(now.toMillis() + minutes * 60_000)
const reminder = (id) => db.collection('reminders').doc(id)
const alert = (id) => db.collection('notifications').doc('reminder_' + id)
const pet = db.collection('pets').doc('synthetic-pet')
const deleting = db.collection('pets').doc('deleting-pet')
const fixtures = {
  short: { reminderDateTime: time(-1), createdAt: time(-2) },
  catchup: { reminderDateTime: time(-12) },
  boundary: { reminderDateTime: time(-15) },
  exact: { reminderDateTime: now },
  future: { reminderDateTime: time(1) },
  historical: { reminderDateTime: time(-16) },
  completed: { reminderDateTime: time(-2), status: 'completed' },
  wrongOwner: { reminderDateTime: time(-2), ownerId: 'other-owner' },
  deleting: { reminderDateTime: time(-2), petId: deleting.id },
}
const data = {
  ownerId: 'synthetic-owner', petId: pet.id, petName: 'Synthetic pet',
  title: 'Grooming test', type: 'Grooming', status: 'upcoming',
}
const workflowIds = ['workflow', 'independent', 'appointment_legacyVisit']
const legacyVisit = pet.collection('appointments').doc('legacyVisit')
const completedHistory = pet.collection('vaccinations').doc('history_workflow')

try {
  // The short reminder is created at 09:07 and due at 09:08, between
  // the 09:06 poll and the 09:09 invocation.
  assert.equal((await processDueReminderNotifications(db, time(-3))).created, 0)
  const batch = db.batch()
  batch.set(pet, { ownerId: data.ownerId })
  batch.set(deleting, { ownerId: data.ownerId, deletionStatus: 'deleting' })
  for (const [id, fields] of Object.entries(fixtures)) {
    batch.set(reminder(id), { ...data, ...fields })
  }
  await batch.commit()

  assert.equal((await alert('short').get()).exists, false)

  const result = await processDueReminderNotifications(db, now)
  assert.equal(result.created, 4)
  for (const id of ['short', 'catchup', 'boundary', 'exact']) {
    const doc = await alert(id).get()
    assert.equal(doc.get('reminderId'), id)
    assert.equal(doc.get('userId'), data.ownerId)
    assert.equal(doc.get('petId'), pet.id)
    assert.equal(doc.get('reminderDateTime').toMillis(), fixtures[id].reminderDateTime.toMillis())
  }
  for (const id of ['future', 'historical', 'completed', 'wrongOwner', 'deleting']) {
    assert.equal((await alert(id).get()).exists, false, id)
  }
  console.log('PASS: short-lead, recent misses, cutoffs, future, completed, and ownership')

  const shortCreated = (await alert('short').get()).get('createdAt')
  assert.equal((await processDueReminderNotifications(db, now)).created, 0)
  assert((await alert('short').get()).get('createdAt').isEqual(shortCreated))
  assert.equal((await reminder('completed').get()).get('status'), 'completed')
  assert.equal((await reminder('short').get()).get('status'), 'upcoming')
  console.log('PASS: repeated runs, stable IDs, and unmodified reminder status')

  const results = await Promise.all([
    processDueReminderNotifications(db, time(1)),
    processDueReminderNotifications(db, time(1)),
  ])
  assert.equal(results.reduce((count, item) => count + item.created, 0), 1)
  assert.equal((await alert('future').get()).get('reminderId'), 'future')
  assert.equal((await db.collection('notifications').get()).size, 5)
  console.log('PASS: concurrent runs create one alert, only once due')

  const preferences = { atEvent: 0, before15: 15, before30: 30, before60: 60, beforeDay: 1440 }
  const types = ['Vaccination', 'Vet Appointment', 'Medication', 'Deworming', 'Grooming', 'Other']
  const futureEvent = new Date('2026-12-05T00:15:00+08:00').getTime()
  for (const type of types) {
    for (const [preference, minutes] of Object.entries(preferences)) {
      const parsed = parseReminderSchedule({
        type, title: 'Synthetic care', clinic: 'Demo clinic', eventMs: futureEvent, preference,
      }, now.toMillis())
      assert.equal(parsed.reminderDateTime.toMillis(), futureEvent - minutes * 60_000)
      assert.equal(parsed.eventDateTime.toMillis(), futureEvent)
      assert.equal(parsed.clinic, types.indexOf(type) < 2 ? 'Demo clinic' : '')
    }
  }
  const base = {
    reminderId: 'workflow', petId: pet.id, type: 'Vaccination', title: 'Vaccine',
    clinic: 'Demo clinic', preference: 'custom', eventMs: time(90).toMillis(), customMs: time(20).toMillis(),
  }
  const save = (request, at = 0, uid = data.ownerId) =>
    saveReminderSchedule(db, uid, request, time(at).toMillis())
  for (const customMs of [time(-1).toMillis(), now.toMillis(), time(91).toMillis(), undefined]) {
    await assert.rejects(save({ ...base, customMs }), { code: 'invalid-argument' })
  }
  await assert.rejects(save(base, 0, null), { code: 'unauthenticated' })
  await assert.rejects(save(base, 0, 'wrong-owner'), { code: 'permission-denied' })
  await assert.rejects(save({ ...base, petId: deleting.id }), { code: 'permission-denied' })
  await save(base)
  await save(base)
  const target = reminder('workflow')
  assert.equal((await target.get()).get('scheduleVersion'), 1)
  assert((await pet.collection('vaccinations').get()).empty)
  const moved = { ...base, expectedVersion: 1, customMs: time(25).toMillis() }
  await save(moved)
  assert.equal((await target.get()).get('notificationRevision'), 0)
  await assert.rejects(save({ ...moved, customMs: time(24).toMillis() }), { code: 'aborted' })
  assert.equal((await processDueReminderNotifications(db, time(24))).created, 0)
  assert.equal((await processDueReminderNotifications(db, time(25))).created, 1)
  const firstAlert = await alert('workflow').get()
  assert.equal(firstAlert.get('eventDateTime').toMillis(), time(90).toMillis())
  assert.match(firstAlert.get('message'), /upcoming event/)
  assert.equal((await target.get()).get('status'), 'upcoming')
  const notes = await save({ ...moved, expectedVersion: 2, notes: 'Bring history' }, 26)
  assert.equal(notes.notificationRearmed, false)
  const second = { ...moved, expectedVersion: 3, eventMs: time(100).toMillis(), customMs: time(40).toMillis() }
  assert.equal((await save(second, 26)).notificationRearmed, true)
  assert.equal((await save(second, 26)).notificationRearmed, false)
  const atNewTime = await Promise.all([
    processDueReminderNotifications(db, time(40)), processDueReminderNotifications(db, time(40)),
  ])
  assert.equal(atNewTime.reduce((sum, result) => sum + result.created, 0), 1)
  const revised = db.collection('notifications').doc(reminderNotificationId('workflow', 1))
  assert.equal((await revised.get()).get('eventDateTime').toMillis(), time(100).toMillis())
  assert((await firstAlert.ref.get()).exists)
  await target.update({ status: 'completed' })
  await assert.rejects(save({ ...second, expectedVersion: 4 }, 41), { code: 'failed-precondition' })
  await completedHistory.set({ status: 'Completed', vaccineName: 'Preserved vaccination' })
  await target.update({ status: 'upcoming' })
  await assert.rejects(save({ ...second, expectedVersion: 4, type: 'Vet Appointment', customMs: time(55).toMillis() }, 41),
    { code: 'failed-precondition' })
  assert.equal((await completedHistory.get()).get('vaccineName'), 'Preserved vaccination')
  await target.update({ status: 'completed' })
  await save({ ...base, reminderId: 'independent', type: 'Other', customMs: time(50).toMillis() }, 41)
  await reminder('independent').update({ status: 'cancelled' })
  assert.equal((await processDueReminderNotifications(db, time(50))).created, 0)
  assert.equal((await alert('independent').get()).exists, false)
  console.log('PASS: all types and preferences, custom validation, ownership, cancellation, completion and deterministic rescheduling')

  await legacyVisit.set({ status: 'Scheduled', appointmentDate: time(120), clinic: 'Existing', extra: 'Preserved' })
  await reminder('appointment_legacyVisit').set({
    ...data, type: 'Vet Appointment', reminderDateTime: time(120), sourceType: 'appointment',
    sourceSlot: 'appointment', sourceId: legacyVisit.id,
  })
  await save({
    ...base, reminderId: 'appointment_legacyVisit', expectedVersion: 0, type: 'Vet Appointment',
    title: 'Vet Appointment - Follow-up', eventMs: time(150).toMillis(), customMs: time(130).toMillis(),
  }, 45)
  assert.equal((await legacyVisit.get()).get('appointmentDate').toMillis(), time(150).toMillis())
  assert.equal((await legacyVisit.get()).get('appointmentType'), 'Follow-up')
  assert.equal((await legacyVisit.get()).get('extra'), 'Preserved')
  assert.equal((await reminder('appointment_legacyVisit').get()).get('sourceId'), legacyVisit.id)
  console.log('PASS: linked legacy appointment is updated in place and unrelated history is preserved')
} finally {
  try {
    const cleanup = db.batch()
    cleanup.delete(pet)
    cleanup.delete(deleting)
    for (const id of Object.keys(fixtures)) {
      cleanup.delete(alert(id))
      cleanup.delete(reminder(id))
    }
    for (const id of workflowIds) {
      cleanup.delete(alert(id))
      cleanup.delete(reminder(id))
    }
    cleanup.delete(db.collection('notifications').doc(reminderNotificationId('workflow', 1)))
    cleanup.delete(legacyVisit)
    cleanup.delete(completedHistory)
    await cleanup.commit()
    console.log('CLEANUP PASS: synthetic documents removed')
  } finally {
    await db.terminate()
    await deleteApp(app)
  }
}
