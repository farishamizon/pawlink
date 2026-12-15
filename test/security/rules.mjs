import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { readFile, writeFile } from 'node:fs/promises'
import {
  assertFails, assertSucceeds, initializeTestEnvironment,
} from '@firebase/rules-unit-testing'
import {
  collection, deleteDoc, deleteField, doc, documentId, getDocFromServer,
  getDocsFromServer, query, setDoc, updateDoc, where, writeBatch,
} from 'firebase/firestore'
import { deleteObject, getMetadata, ref, uploadBytes } from 'firebase/storage'

const projectId = 'demo-pawlink'
const host = '127.0.0.1'
const ports = { auth: 9099, firestore: 8080, functions: 5001, storage: 9199 }
const bucket = 'gs://demo-pawlink.appspot.com'
const runId = 'rules' + randomUUID().replaceAll('-', '')
const ownerId = runId + 'owner'
const otherId = runId + 'other'
const petId = runId + 'pet'
const newPetId = runId + 'newpet'
const publicId = runId + 'public'
const photoPath = 'pet_photos/' + petId + '/profile.jpg'
const rows = []
const ownedPet = { ownerId, name: 'Synthetic pet', lostMode: false }
const publicPet = { name: ownedPet.name, species: 'Cat', lostPetMode: false }
const legacyReminder = {
  ownerId, petId, petName: ownedPet.name, title: 'Legacy reminder', type: 'Other',
  notes: '', status: 'upcoming', createdAt: new Date(0), reminderDateTime: new Date(60000),
}
const updatedReminder = {
  ...legacyReminder, eventDateTime: new Date(120000), scheduleVersion: 1, notificationRevision: 1,
  notificationPreference: 'custom', clinic: '', details: '',
}
const backend = {
  'publicPetLinks': publicId,
  'lostPetOtpChallenges': runId,
  'lostPetOtpRateLimits': ownerId,
  'lostPetActivityLogs': runId,
  'foundPetReportRateLimits': runId,
  'deviceTokens': runId,
}
const fixtures = [
  ['reminders', runId + 'legacy', legacyReminder],
  ['reminders', runId + 'updated', updatedReminder],
  ['users', ownerId, { name: 'Synthetic owner' }],
  ['pets', petId, { ...ownedPet, publicId, privateNotes: 'Fixture' }],
  ['pets/' + petId + '/medicalNotes', runId, { text: 'Synthetic note' }],
  ['publicPets', publicId, publicPet],
  ...Object.entries(backend).map(([path, id]) => [path, id, { fixture: runId }]),
]

function describe(error) {
  return [error.code, error.message].filter(Boolean).join(' ')
}

async function check(id, expected, operation, verify = () => {}) {
  let actual
  let status = 'PASS'
  let classification = 'Policy assertion'
  const observe = Promise.resolve().then(operation).then(
    (value) => {
      actual = 'Allowed'
      return value
    },
    (error) => {
      actual = describe(error)
      throw error
    },
  )
  try {
    if (expected === 'Deny') await assertFails(observe)
    else verify(await assertSucceeds(observe))
  } catch (error) {
    status = 'FAIL'
    classification = expected === 'Deny' && actual === 'Allowed'
      ? 'Unexpected authorization on synthetic fixture'
      : 'Positive control, fixture, or service error'
    actual = [actual, describe(error)].filter(Boolean).join(' | ')
  }
  rows.push({ id, expected, actual, status, classification })
  return status === 'PASS'
}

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

async function firestoreTests(owner, other, anonymous) {
  const get = (db, path, id) => getDocFromServer(doc(db, path, id))
  const exists = (snapshot) => assert(snapshot.exists(), 'Expected fixture is absent')
  const pet = doc(owner, 'pets', petId)
  const create = doc(owner, 'pets', newPetId)
  const publicRef = doc(owner, 'publicPets', publicId)

  await check('FS-01', 'Allow', () => get(owner, 'users', ownerId), exists)
  await check('FS-02', 'Allow', () => updateDoc(doc(owner, 'users', ownerId), { name: 'Updated fixture' }))
  await check('FS-03', 'Deny', () => get(other, 'users', ownerId))
  await check('FS-04', 'Deny', () => get(anonymous, 'users', ownerId))
  await check('FS-05', 'Deny', () => updateDoc(doc(other, 'users', ownerId), { name: 'Changed fixture' }))
  await check('FS-06', 'Allow', () => get(owner, 'pets', petId), exists)
  const ownerPets = (db) => getDocsFromServer(
    query(collection(db, 'pets'), where('ownerId', '==', ownerId)),
  )
  await check('FS-26', 'Allow', () => ownerPets(owner), (snapshot) => {
    assert(snapshot.docs.some((pet) => pet.id === petId), 'Expected pet in owner query')
  })
  await check('FS-27', 'Deny', () => ownerPets(other))
  await check('FS-07', 'Deny', () => get(other, 'pets', petId))
  await check('FS-08', 'Deny', () => get(anonymous, 'pets', petId))
  await check('FS-09', 'Allow', () => setDoc(create, ownedPet))
  await check('FS-10', 'Allow', () => updateDoc(pet, { privateNotes: 'Updated fixture' }))
  await check('FS-11', 'Deny', () => updateDoc(doc(other, 'pets', petId), { privateNotes: 'Changed fixture' }))
  await check('FS-12', 'Deny', () => updateDoc(pet, { ownerId: otherId }))
  await check('FS-13', 'Deny', () => updateDoc(pet, { publicId: runId + 'replacement' }))
  await check('FS-14', 'Deny', () => updateDoc(pet, { publicId: deleteField() }))
  await check('QR-version/client-update', 'Deny', () => updateDoc(pet, { qrTagVersion: 1 }))
  await check('QR-retirement/client-create', 'Deny', () =>
    setDoc(doc(owner, 'revokedPetQrTags', runId), { fixture: runId }))
  await check('FS-15', 'Deny', () => updateDoc(pet, { lostMode: true }))
  await check('FS-16', 'Deny', () => updateDoc(pet, { deletionStatus: 'deleting' }))
  await check('FS-17', 'Deny', () => setDoc(doc(owner, 'pets', runId + 'lost'), { ...ownedPet, lostMode: true }))
  await check('FS-18', 'Deny', () => setDoc(doc(owner, 'pets', runId + 'linked'), { ...ownedPet, publicId }))
  await check('FS-19', 'Deny', () => setDoc(doc(other, 'pets', runId + 'foreign'), ownedPet))

  const notes = 'pets/' + petId + '/medicalNotes'
  await check('FS-20', 'Allow', () => get(owner, notes, runId), exists)
  await check('FS-21', 'Deny', () => get(other, notes, runId))
  await check('FS-22', 'Allow', () => updateDoc(doc(owner, notes, runId), { text: 'Updated fixture' }))
  await check('FS-23', 'Deny', () => updateDoc(doc(other, notes, runId), { text: 'Changed fixture' }))

  await check('PUB-01', 'Allow', () => get(anonymous, 'publicPets', publicId), (snapshot) => {
    assert.deepEqual(snapshot.data(), publicPet)
  })
  for (const [id, db] of [['PUB-02', anonymous], ['PUB-03', owner]]) {
    await check(id, 'Deny', () => getDocsFromServer(
      query(collection(db, 'publicPets'), where(documentId(), '==', publicId)),
    ))
  }
  await check('PUB-04', 'Deny', () => updateDoc(publicRef, { name: 'Changed fixture' }))
  await check('PUB-05', 'Deny', () => setDoc(doc(other, 'publicPets', runId + 'newpublic'), publicPet))
  await check('PUB-06', 'Deny', () => deleteDoc(publicRef))

  for (const [path, id] of Object.entries(backend)) {
    const record = doc(owner, path, id)
    await check(path + '/get', 'Deny', () => get(owner, path, id))
    await check(path + '/create', 'Deny', () => setDoc(doc(owner, path, runId + 'new'), { fixture: runId }))
    await check(path + '/update', 'Deny', () => updateDoc(record, { fixture: 'Changed fixture' }))
    await check(path + '/delete', 'Deny', () => deleteDoc(record))
  }

  const legacy = doc(owner, 'reminders', runId + 'legacy')
  const modern = doc(owner, 'reminders', runId + 'updated')
  await check('Reminder/legacy-read', 'Allow', () => get(owner, 'reminders', legacy.id), exists)
  await check('Reminder/legacy-reschedule', 'Allow', () =>
    updateDoc(legacy, { reminderDateTime: new Date(90000) }))
  await check('Reminder/updated-read', 'Allow', () => get(owner, 'reminders', modern.id), exists)
  await check('Reminder/updated-legacy-reschedule', 'Deny', () =>
    updateDoc(modern, { reminderDateTime: new Date(90000) }))
  await check('Reminder/updated-client-revision', 'Deny', () => updateDoc(modern, { notificationRevision: 2 }))
  await check('Reminder/updated-complete', 'Allow', () => updateDoc(modern, { status: 'completed' }))
  await check('Reminder/cross-owner-read', 'Deny', () => get(other, 'reminders', modern.id))
  for (const collection of ['productionFoundMediaControl', 'productionFoundMediaDrafts',
    'productionFoundMediaQuotas', 'productionFoundMediaBindings']) {
    await check(collection + '/client-write', 'Deny', () =>
      setDoc(doc(owner, collection, runId), { fixture: runId }))
  }
}

async function storageTests(owner, other, anonymous) {
  const object = ref(owner, photoPath)
  const foreign = ref(other, photoPath)
  const publicObject = ref(anonymous, photoPath)
  const image = new Uint8Array([255, 216, 255, 217])
  const upload = (target, contentType = 'image/jpeg', bytes = image) =>
    uploadBytes(target, bytes, { contentType })

  if (!await check('ST-01', 'Allow', () => upload(object))) {
    const expectations = ['Allow', 'Deny', 'Deny', 'Deny', 'Deny', 'Deny', 'Allow', 'Allow', 'Allow', 'Allow', 'Deny']
    for (const [index, expected] of expectations.entries()) {
      rows.push({
        id: 'ST-' + String(index + 2).padStart(2, '0'), expected,
        actual: 'Skipped because ST-01 failed', status: 'SKIP', classification: 'Blocked by positive control',
      })
    }
    return
  }
  await check('ST-02', 'Allow', () => getMetadata(publicObject), (metadata) => {
    assert.equal(metadata.fullPath, photoPath)
  })
  await check('ST-03', 'Deny', () => upload(foreign))
  await check('ST-04', 'Deny', () => deleteObject(foreign))
  await check('ST-05', 'Deny', () => upload(publicObject))
  await check('ST-06', 'Deny', () => upload(object, 'text/plain'))
  await check('ST-07', 'Deny', () => upload(object, 'image/jpeg', new Uint8Array(5 * 1024 * 1024)))
  await check('ST-08', 'Allow', () => upload(object, 'image/jpeg', new Uint8Array(5 * 1024 * 1024 - 1)))
  await check('ST-09', 'Allow', () => upload(object, 'image/png'))
  await check('ST-10', 'Allow', () => upload(object, 'image/webp'))
  if (await check('ST-11', 'Allow', () => deleteObject(object))) {
    await check('ST-12', 'Deny', () => upload(foreign))
  } else {
    rows.push({ id: 'ST-12', expected: 'Deny', actual: 'Skipped because ST-11 failed',
      status: 'SKIP', classification: 'Blocked by positive control' })
  }
}

let env
let seeded = false
try {
  await preflight()
  env = await initializeTestEnvironment({
    projectId,
    firestore: { host, port: ports.firestore },
    storage: { host, port: ports.storage },
  })
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore()
    const batch = writeBatch(db)
    for (const [path, id, data] of fixtures) batch.set(doc(db, path, id), data)
    await batch.commit()
  })
  seeded = true
  const owner = env.authenticatedContext(ownerId)
  const other = env.authenticatedContext(otherId)
  const anonymous = env.unauthenticatedContext()
  const ownerDb = owner.firestore()
  const otherDb = other.firestore()
  await firestoreTests(ownerDb, otherDb, anonymous.firestore())
  await storageTests(owner.storage(bucket), other.storage(bucket), anonymous.storage(bucket))
  await check('FS-24', 'Deny', () => deleteDoc(doc(otherDb, 'pets', petId)))
  await check('FS-25', 'Deny', () => deleteDoc(doc(ownerDb, 'pets', newPetId)))
} catch (error) {
  rows.push({
    id: 'SETUP', expected: 'Local fixture setup succeeds', actual: describe(error),
    status: 'FAIL', classification: 'Setup error',
  })
} finally {
  if (env && seeded) {
    await check('CLEANUP', 'Allow', () => env.withSecurityRulesDisabled(async (context) => {
      try {
        await deleteObject(ref(context.storage(bucket), photoPath))
      } catch (error) {
        if (error.code !== 'storage/object-not-found') throw error
      } finally {
        const db = context.firestore()
        const batch = writeBatch(db)
        const extra = [
          ...['newpet', 'lost', 'linked', 'foreign'].map((suffix) => ['pets', runId + suffix]),
          ['publicPets', runId + 'newpublic'],
          ...Object.keys(backend).map((path) => [path, runId + 'new']),
        ]
        for (const [path, id] of [...fixtures, ...extra]) batch.delete(doc(db, path, id))
        await batch.commit()
      }
    }))
  }
  if (env) await check('TEARDOWN', 'Allow', () => env.cleanup())
  await writeFile(new URL('security-report.json', import.meta.url), JSON.stringify({
    projectId, runId, generatedAt: new Date().toISOString(), tests: rows,
  }, null, 2) + '\n')
  console.table(rows)
  process.exitCode = rows.some(({ status }) => status === 'FAIL') ? 1 : 0
}
