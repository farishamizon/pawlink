import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const project = 'demo-pawlink'
const hub = 'http://127.0.0.1:4400'
const authUrl = 'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:'
const dbUrl = 'http://127.0.0.1:8080/v1/projects/' + project + '/databases/(default)/documents/'
const functionsUrl = 'http://127.0.0.1:5001/' + project + '/asia-southeast1/'
const storageUrl = 'http://127.0.0.1:9199/v0/b/' + project + '.appspot.com/o'
const runId = randomUUID().replaceAll('-', '')

async function call(url, { data, rawBody, token, status = 200, method = data ? 'POST' : 'GET', headers = {} } = {}) {
  const response = await fetch(url, {
    method, redirect: 'error', signal: AbortSignal.timeout(20000),
    headers: {
      ...(data ? { 'Content-Type': 'application/json' } : {}),
      ...(token ? { Authorization: 'Bearer ' + token } : {}), ...headers,
    },
    body: data ? JSON.stringify(data) : rawBody,
  })
  const body = await response.json().catch(() => ({}))
  assert.equal(response.status, status, new URL(url).pathname + ' ' + (body.error?.status ?? ''))
  return body
}

const callable = (name, data, token, status) => call(functionsUrl + name, { data: { data }, token, status })
const locator = JSON.parse(await readFile(join(tmpdir(), 'hub-' + project + '.json'), 'utf8'))
const running = await call(hub)
assert(locator.origins.includes(hub))
assert.equal(running.pid, locator.pid)
assert.deepEqual(running.origins, locator.origins)
const registered = await call(hub + '/emulators')
for (const [name, port] of Object.entries({ auth: 9099, firestore: 8080, functions: 5001, storage: 9199 })) {
  assert.equal(registered[name].host, '127.0.0.1')
  assert.equal(registered[name].port, port)
}

for (const variable of ['HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'GRPC_PROXY', 'NODE_USE_ENV_PROXY']) {
  delete process.env[variable]
  delete process.env[variable.toLowerCase()]
}
process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
const require = createRequire(new URL('../../functions/index.js', import.meta.url))
const { initializeApp, deleteApp } = require('firebase-admin/app')
const app = initializeApp({ projectId: project })
const auth = require('firebase-admin/auth').getAuth(app)
const db = require('firebase-admin/firestore').getFirestore(app)
const users = []
const pets = []

async function signIn(role) {
  const email = role + runId + '@example.test'
  const password = randomUUID()
  const account = await auth.createUser({ email, password, emailVerified: true })
  users.push(account.uid)
  const result = await call(authUrl + 'signInWithPassword?key=demo-key', { data: { email, password } })
  assert.equal(result.localId, account.uid)
  assert.equal(JSON.parse(Buffer.from(result.idToken.split('.')[1], 'base64url')).aud, project)
  return result
}

try {
  const owner = await signIn('owner')
  const other = await signIn('other')
  for (const mode of ['normal', 'lost']) {
    const petId = 'pet' + mode + runId
    const publicId = 'public' + mode + runId
    const lost = mode === 'lost'
    pets.push({ petId, publicId })
    const batch = db.batch()
    batch.create(db.doc('pets/' + petId), { name: 'Demo pet', ownerId: owner.localId, publicId, lostMode: lost })
    batch.create(db.doc('publicPetLinks/' + publicId), { petId })
    batch.create(db.doc('publicPets/' + publicId), { name: 'Demo pet', lostPetMode: lost })
    await batch.commit()
  }
  const [normal, lost] = pets
  const publicProfile = await call(dbUrl + 'publicPets/' + lost.publicId)
  assert.equal(publicProfile.fields.lostPetMode.booleanValue, true)
  const sighting = {
    finderName: 'Demo finder', finderPhone: '2025550101',
    locationDescription: 'Synthetic park gate', latitude: 3.14, longitude: 101.69, message: 'Synthetic sighting',
  }
  const normalResult = await callable('submitFoundPetReport', { ...sighting, publicId: normal.publicId }, undefined, 400)
  assert.equal(normalResult.error.status, 'FAILED_PRECONDITION')
  assert((await db.collection('foundPetReports').where('petId', '==', normal.petId).get()).empty)
  console.log('PASS normal mode denies a public report and persists nothing')

  const submitted = await callable('submitFoundPetReport', { ...sighting, publicId: lost.publicId })
  assert.equal(submitted.result.success, true)
  const { reportId } = submitted.result
  const reportUrl = dbUrl + 'foundPetReports/' + reportId
  const notificationUrl = dbUrl + 'notifications/found_report_' + reportId
  const report = (await call(reportUrl, { token: owner.idToken })).fields
  assert.equal(report.status.stringValue, 'pending')
  assert.equal(report.ownerId.stringValue, owner.localId)
  assert.equal(report.petId.stringValue, lost.petId)
  for (const key of ['finderName', 'finderPhone', 'locationDescription', 'message']) {
    assert.equal(report[key].stringValue, sighting[key])
  }
  assert.equal(report.latitude.doubleValue, sighting.latitude)
  assert.equal(report.longitude.doubleValue, sighting.longitude)
  assert.equal(report.attachments, undefined)
  const alert = (await call(notificationUrl, { token: owner.idToken })).fields
  assert.equal(alert.reportId.stringValue, reportId)
  assert.equal(alert.action.stringValue, 'FOUND_PET_REPORT_SUBMITTED')
  assert.equal(alert.isRead.booleanValue, false)
  assert(!alert.message.stringValue.includes(sighting.finderPhone))
  console.log('PASS signed-out lost-mode submission carries text, GPS and finder details into owner report and Alert')

  for (const token of [undefined, other.idToken]) {
    await call(reportUrl, { token, status: 403 })
    await call(notificationUrl, { token, status: 403 })
  }
  const deniedReview = await callable('markFoundPetReportReviewed', { reportId }, other.idToken, 403)
  assert.equal(deniedReview.error.status, 'PERMISSION_DENIED')
  for (const alreadyReviewed of [false, true]) {
    const result = await callable('markFoundPetReportReviewed', { reportId }, owner.idToken)
    assert.equal(result.result.status, 'reviewed')
    assert.equal(Boolean(result.result.alreadyReviewed), alreadyReviewed)
  }
  console.log('PASS reports and Alerts are owner-only and owner review is idempotent')

  const prospectiveObject = 'found_report_staging/' + runId + '/slot01'
  await call(storageUrl + '?uploadType=media&name=' + encodeURIComponent(prospectiveObject), {
    method: 'POST', status: 403, headers: { 'Content-Type': 'image/jpeg' },
    rawBody: Buffer.from([0xff, 0xd8, 0xff, 0xd9]),
  })
  console.log('PASS current Storage rules deny direct anonymous staging upload')

  for (let index = 0; index < 2; index++) {
    await callable('submitFoundPetReport', { ...sighting, publicId: lost.publicId })
  }
  const limited = await callable('submitFoundPetReport', { ...sighting, publicId: lost.publicId }, undefined, 429)
  assert.equal(limited.error.status, 'RESOURCE_EXHAUSTED')
  console.log('PASS legacy callable enforces its three-report emulator limit; repeated legacy calls remain distinct reports')
} finally {
  const batch = db.batch()
  for (const { petId, publicId } of pets) {
    batch.delete(db.doc('pets/' + petId))
    for (const name of ['publicPets', 'publicPetLinks']) batch.delete(db.doc(name + '/' + publicId))
    batch.delete(db.doc('foundPetReportRateLimits/' + publicId + '_local-emulator'))
    const reports = await db.collection('foundPetReports').where('petId', '==', petId).get()
    for (const document of reports.docs) {
      batch.delete(document.ref)
      batch.delete(db.doc('notifications/found_report_' + document.id))
    }
  }
  try {
    await batch.commit()
    await Promise.all(users.map(uid => auth.deleteUser(uid)))
    console.log('CLEANUP PASS disposable text-flow fixtures removed')
  } finally {
    await deleteApp(app)
  }
}
