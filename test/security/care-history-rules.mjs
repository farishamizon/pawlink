import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing'
import {
  doc, getDocFromServer, setDoc, updateDoc, writeBatch, Timestamp, serverTimestamp,
} from 'firebase/firestore'

const projectId = 'demo-pawlink'
const host = '127.0.0.1'
const ports = { auth: 9099, firestore: 8080, functions: 5001, storage: 9199 }
const petId = 'carePhaseA' + randomUUID().replaceAll('-', '')
const ownerId = petId + 'owner'
const cleanupPaths = [
  ['pets', petId], ['pets', petId, 'vaccinations', 'history'],
  ['pets', petId, 'medicalNotes', 'note'], ['pets', petId, 'medicalNotes', 'diary'],
  ['reminders', petId + 'task'], ['reminders', petId + 'nextDose'], ['reminders', petId + 'scheduled'],
]

async function hubJson(path) {
  const response = await fetch('http://127.0.0.1:4400' + path, {
    redirect: 'error',
    signal: AbortSignal.timeout(5000),
  })
  assert.equal(response.status, 200, 'Emulator hub request failed')
  return response.json()
}

async function preflight() {
  for (const name of ['GCLOUD_PROJECT', 'GOOGLE_CLOUD_PROJECT', 'GCP_PROJECT']) {
    assert([undefined, projectId].includes(process.env[name]), 'Unexpected ' + name)
  }
  for (const name of [
    'FIREBASE_CONFIG', 'GOOGLE_APPLICATION_CREDENTIALS', 'FIREBASE_TOKEN',
    'FIREBASE_DATABASE_EMULATOR_HOST',
    'HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'GRPC_PROXY',
    'http_proxy', 'https_proxy', 'all_proxy', 'grpc_proxy',
    'NODE_USE_ENV_PROXY', 'NODE_OPTIONS',
  ]) {
    assert(!process.env[name], 'Unset ' + name + ' for the local test process')
  }
  for (const [service, port] of Object.entries({ ...ports, hub: 4400 })) {
    const name = 'FIREBASE_' + service.toUpperCase() + '_EMULATOR_HOST'
    assert([undefined, host + ':' + port].includes(process.env[name]), 'Unexpected ' + name)
  }
  for (const [name, port] of [
    ['FIRESTORE_EMULATOR_HOST', 8080], ['FIREBASE_EMULATOR_HUB', 4400],
  ]) {
    assert([undefined, host + ':' + port].includes(process.env[name]), 'Unexpected ' + name)
  }
  const locator = JSON.parse(await readFile(join(tmpdir(), 'hub-' + projectId + '.json'), 'utf8'))
  const hub = await hubJson('/')
  assert(locator.origins?.includes('http://127.0.0.1:4400'), 'Missing demo hub origin')
  assert(Number.isSafeInteger(locator.pid) && locator.pid > 0, 'Invalid demo hub PID')
  assert.equal(hub.pid, locator.pid, 'Hub does not match the demo project locator')
  assert.equal(hub.version, locator.version, 'Hub locator version mismatch')
  assert.deepEqual(hub.origins, locator.origins, 'Hub locator origins mismatch')
  const emulators = await hubJson('/emulators')
  for (const [service, port] of Object.entries(ports)) {
    assert.equal(emulators[service]?.host, host, 'Unexpected ' + service + ' host')
    assert.equal(emulators[service]?.port, port, 'Unexpected ' + service + ' port')
  }
}

await preflight()
const env = await initializeTestEnvironment({ projectId, firestore: { host, port: ports.firestore } })
try {
  const owner = env.authenticatedContext(ownerId).firestore()
  const other = env.authenticatedContext(petId + 'other').firestore()
  const anon = env.unauthenticatedContext().firestore()
  const at = Timestamp.now()
  const later = Timestamp.fromMillis(at.toMillis() + 86400000)
  const vaccine = ['pets', petId, 'vaccinations', 'history']
  const note = ['pets', petId, 'medicalNotes', 'note']
  const diary = ['pets', petId, 'medicalNotes', 'diary']
  const task = ['reminders', petId + 'task']
  const nextDose = ['reminders', petId + 'nextDose']
  const reminder = {
    ownerId, petId, petName: 'Synthetic pet', title: 'Vaccination',
    type: 'Vaccination', reminderDateTime: later, notes: '',
    status: 'upcoming', createdAt: serverTimestamp(),
  }
  await assertSucceeds(setDoc(doc(owner, 'pets', petId), { ownerId, name: reminder.petName, lostMode: false }))
  await assertSucceeds(setDoc(doc(owner, ...task), reminder))
  await assertSucceeds(updateDoc(doc(owner, ...task), { status: 'completed' }))
  assert.equal((await assertSucceeds(getDocFromServer(doc(owner, ...vaccine)))).exists(), false)
  console.log('CARE-RULES-01 PASS: task completion can persist without history')

  const batch = writeBatch(owner)
  batch.set(doc(owner, ...vaccine), {
    vaccineName: 'Test vaccine', vaccinationDate: at, actualVaccinationDate: at,
    nextDueDate: later, status: 'Completed', completedAt: serverTimestamp(),
  })
  batch.set(doc(owner, ...nextDose), {
    ...reminder, sourceType: 'vaccination', sourceId: 'history', sourceSlot: 'nextDose',
  })
  await assertSucceeds(batch.commit())
  await assertSucceeds(updateDoc(doc(owner, ...nextDose), { reminderDateTime: Timestamp.fromMillis(later.toMillis() + 86400000) }))
  await assertSucceeds(updateDoc(doc(owner, ...task), { status: 'upcoming' }))
  assert.equal((await assertSucceeds(getDocFromServer(doc(owner, ...vaccine)))).get('status'), 'Completed')
  console.log('CARE-RULES-02 PASS: atomic history/next-dose creation, reschedule, and task reopening')

  for (const [path, kind] of [[note, 'medical'], [diary, 'diary']]) {
    await assertSucceeds(setDoc(doc(owner, ...path), { title: kind, entryKind: kind, entryDate: at, notes: '', photoPaths: [] }))
    assert.equal((await assertSucceeds(getDocFromServer(doc(owner, ...path)))).get('entryKind'), kind)
  }
  for (const path of [vaccine, note, diary, task, nextDose]) {
    for (const client of [other, anon]) {
      await assertFails(getDocFromServer(doc(client, ...path)))
      await assertFails(updateDoc(doc(client, ...path), { notes: 'Foreign write' }))
    }
  }
  console.log('CARE-RULES-03 PASS: note and diary writes remain owner-only along with history and reminders')

  const scheduled = ['reminders', petId + 'scheduled']
  const timing = {
    eventDateTime: Timestamp.fromMillis(later.toMillis() + 60_000),
    notificationPreference: 'custom', notificationRevision: 0, scheduleVersion: 1, clinic: '', details: '',
  }
  await assertFails(setDoc(doc(owner, ...scheduled), { ...reminder, ...timing }))
  await env.withSecurityRulesDisabled(context =>
    setDoc(doc(context.firestore(), ...scheduled), { ...reminder, ...timing }))
  await assertFails(updateDoc(doc(owner, ...scheduled), { reminderDateTime: at }))
  await assertFails(updateDoc(doc(owner, ...scheduled), { notificationRevision: 1 }))
  await assertFails(updateDoc(doc(other, ...scheduled), { status: 'completed' }))
  await assertSucceeds(updateDoc(doc(owner, ...scheduled), { status: 'completed' }))
  await assertSucceeds(updateDoc(doc(owner, ...scheduled), { status: 'upcoming' }))
  await assertSucceeds(updateDoc(doc(owner, ...scheduled), { status: 'cancelled' }))
  await assertFails(updateDoc(doc(owner, ...scheduled), { status: 'upcoming' }))
  console.log('CARE-RULES-04 PASS: separated timing is server-owned and owner cancellation is terminal')
} finally {
  try {
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore()
      const batch = writeBatch(db)
      for (const path of cleanupPaths) batch.delete(doc(db, ...path))
      await batch.commit()
    })
    console.log('CLEANUP PASS')
  } finally {
    await env.cleanup()
  }
}
