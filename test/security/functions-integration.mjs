import assert from 'node:assert/strict'
import { createHmac, randomUUID } from 'node:crypto'
import { readFile, writeFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { initializeTestEnvironment } from '@firebase/rules-unit-testing'
import {
  collection, deleteDoc, doc, getDocFromServer, getDocsFromServer, query,
  serverTimestamp, setDoc, Timestamp, where, writeBatch,
} from 'firebase/firestore'

const projectId = 'demo-pawlink'
const host = '127.0.0.1'
const ports = { auth: 9099, firestore: 8080, functions: 5001, storage: 9199 }
const region = 'asia-southeast1'
const runId = 'functions' + randomUUID().replaceAll('-', '')
const ownerId = runId + 'owner'
const otherId = runId + 'other'
const petId = runId + 'pet'
const publicId = runId + 'public'
const email = (uid) => uid + '@example.test'
const phoneNumber = '+12025550123'
const fixtureCode = '314159'
const dummySecret = 'pawlink-emulator-only-placeholder'
const challengeId = ownerId + '_' + petId
const callableNames = new Set([
  'requestLostPetOTP', 'verifyLostPetOTP', 'deactivateLostPetMode', 'getLostPetContact',
])
const rows = []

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

async function post(url, payload, token) {
  const response = await fetch(url, {
    method: 'POST',
    redirect: 'error',
    signal: AbortSignal.timeout(40000),
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: 'Bearer ' + token } : {}),
    },
    body: JSON.stringify(payload),
  })
  return { http: response.status, body: await response.json() }
}

async function signIn(uid, password) {
  const reply = await post(
    'http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=pawlink-demo',
    { email: email(uid), password, returnSecureToken: true },
  )
  assert.equal(reply.http, 200, 'Synthetic Auth sign-in failed')
  assert.equal(reply.body.localId, uid)
  assert.equal(typeof reply.body.idToken, 'string')
  return reply.body.idToken
}

function call(name, token, data) {
  assert(callableNames.has(name))
  return post('http://127.0.0.1:5001/' + projectId + '/' + region + '/' + name, { data }, token)
}

async function outcome(promise, http, status, verify = () => {}) {
  const reply = await promise
  const actual = reply.http === 200 ? '200 OK' : reply.http + ' ' + (reply.body.error?.status ?? 'UNKNOWN')
  assert.equal(actual, http + ' ' + status, 'Callable returned unexpected status')
  verify(reply.body.result)
  return actual
}

const allowed = (promise, verify) => outcome(promise, 200, 'OK', verify)

function privateContact(result) {
  assert.equal(result.available, false)
  assert.equal(result.phoneNumber, undefined)
  assert.equal(result.emailAddress, undefined)
}

async function check(id, expected, operation) {
  try {
    rows.push({ id, expected, actual: await operation(), status: 'PASS' })
  } catch (error) {
    rows.push({ id, expected, actual: error.message, status: 'FAIL' })
    throw error
  }
}

let env
let adminApp
let auth
let deleteApp
let ownerToken
let otherToken
const createdUsers = []
let fixtureWritesStarted = false
const fixturePaths = [
  ['users', ownerId], ['pets', petId], ['publicPets', publicId], ['publicPetLinks', publicId],
  ['lostPetOtpChallenges', challengeId], ['lostPetOtpChallenges', otherId + '_' + petId],
  ['lostPetOtpRateLimits', ownerId], ['lostPetOtpRateLimits', otherId],
]

const withDb = (operation) => env.withSecurityRulesDisabled((context) => operation(context.firestore()))

async function seedChallenge(expiryOffset, attempts = 0) {
  await withDb(async (db) => {
    const now = Date.now()
    const otpHash = createHmac('sha256', dummySecret)
      .update(ownerId + ':' + petId + ':' + fixtureCode).digest('hex')
    await setDoc(doc(db, 'lostPetOtpChallenges', challengeId), {
      uid: ownerId, petId, requestId: runId, otpHash, attempts, deliveryStatus: 'sent',
      createdAt: Timestamp.fromMillis(now - 1000), lastRequestedAt: Timestamp.fromMillis(now - 1000),
      expiresAt: Timestamp.fromMillis(now + expiryOffset),
    })
  })
}

async function setRate(requestCount, failureCount) {
  await withDb((db) => setDoc(doc(db, 'lostPetOtpRateLimits', ownerId), {
    uid: ownerId, windowStart: serverTimestamp(), requestCount, failureCount,
  }))
}

function ownedRecords(db, path, field) {
  return getDocsFromServer(query(collection(db, path), where(field, '==', ownerId)))
}

async function verifyState(active, actions) {
  await withDb(async (db) => {
    const [pet, publicPet, challenge, audits, notifications] = await Promise.all([
      getDocFromServer(doc(db, 'pets', petId)), getDocFromServer(doc(db, 'publicPets', publicId)),
      getDocFromServer(doc(db, 'lostPetOtpChallenges', challengeId)),
      ownedRecords(db, 'lostPetActivityLogs', 'ownerId'), ownedRecords(db, 'notifications', 'userId'),
    ])
    assert.equal(pet.get('lostMode'), active)
    assert.equal(publicPet.get('lostPetMode'), active)
    assert.equal(challenge.exists(), false, 'Consumed challenge remains')
    assert.deepEqual(audits.docs.map((record) => record.get('action')).sort(), [...actions].sort())
    assert.equal(notifications.size, actions.length)
    for (const audit of audits.docs) {
      assert.equal(audit.get('petId'), petId)
      assert.equal(audit.get('publicId'), publicId)
      assert(audit.get('createdAt') instanceof Timestamp)
      const notification = notifications.docs.find((record) => record.id === 'security_' + audit.id)
      assert.equal(notification?.get('auditLogId'), audit.id)
      assert.equal(notification?.get('action'), audit.get('action'))
      assert.equal(notification?.get('petId'), petId)
    }
  })
  return 'Mode flags, challenge, and fixture audit/notification records match'
}

const activation = 'LOST_MODE_ACTIVATED'
const deactivation = 'LOST_MODE_DEACTIVATED'
const cases = [
  ['CF-01', 'Normal Mode returns no contact', () =>
    allowed(call('getLostPetContact', undefined, { publicId }), privateContact)],
  ['CF-02', 'Non-owner OTP request receives 403 PERMISSION_DENIED', (_, other) =>
    outcome(call('requestLostPetOTP', other, { petId }), 403, 'PERMISSION_DENIED')],
  ['CF-19', 'Non-owner verification receives the ownership denial', async (_, other) => {
    const reply = await call('verifyLostPetOTP', other, { petId, code: '000000' })
    assert.equal(reply.http, 403)
    assert.equal(reply.body.error?.status, 'PERMISSION_DENIED')
    assert.equal(reply.body.error?.message, 'Pet not found or access denied.')
    return '403 PERMISSION_DENIED (ownership check)'
  }],
  ['CF-03', 'Signed-out deactivation receives 401 UNAUTHENTICATED', () =>
    outcome(call('deactivateLostPetMode', undefined, { petId }), 401, 'UNAUTHENTICATED')],
  ['CF-04', 'Owner OTP request succeeds in simulated delivery mode', (owner) =>
    allowed(call('requestLostPetOTP', owner, { petId }), (result) => {
      assert.equal(result.success, true)
      assert.equal(result.expiresInSeconds, 300)
    })],
  ['CF-05', 'Immediate repeat receives 429 RESOURCE_EXHAUSTED (cooldown)', (owner) =>
    outcome(call('requestLostPetOTP', owner, { petId }), 429, 'RESOURCE_EXHAUSTED')],
  ['CF-06', 'At five requests in the active window, receive 429 RESOURCE_EXHAUSTED', async (owner) => {
    await withDb((db) => deleteDoc(doc(db, 'lostPetOtpChallenges', challengeId)))
    await setRate(5, 0)
    return outcome(call('requestLostPetOTP', owner, { petId }), 429, 'RESOURCE_EXHAUSTED')
  }],
  ['CF-07', 'An expired valid fixture challenge receives 504 DEADLINE_EXCEEDED', async (owner) => {
    await setRate(0, 0)
    await seedChallenge(-60000)
    return outcome(call('verifyLostPetOTP', owner, { petId, code: fixtureCode }), 504, 'DEADLINE_EXCEEDED')
  }],
  ['CF-08', 'An active account failure cap receives 429 RESOURCE_EXHAUSTED', async (owner) => {
    await setRate(0, 10)
    await seedChallenge(300000)
    return outcome(call('verifyLostPetOTP', owner, { petId, code: fixtureCode }), 429, 'RESOURCE_EXHAUSTED')
  }],
  ['CF-18', 'A challenge at its five-attempt cap receives 429 RESOURCE_EXHAUSTED', async (owner) => {
    await setRate(0, 0)
    await seedChallenge(300000, 5)
    return outcome(call('verifyLostPetOTP', owner, { petId, code: fixtureCode }), 429, 'RESOURCE_EXHAUSTED')
  }],
  ['CF-09', 'A fresh challenge permits exactly one successful concurrent owner verification', async (owner) => {
    await setRate(0, 0)
    await seedChallenge(300000)
    const settled = await Promise.allSettled([
      call('verifyLostPetOTP', owner, { petId, code: fixtureCode }),
      call('verifyLostPetOTP', owner, { petId, code: fixtureCode }),
    ])
    const replies = settled.map((reply) => {
      if (reply.status === 'rejected') throw reply.reason
      return reply.value
    })
    const results = replies.map(({ http, body }) =>
      http === 200 && body.result?.lostPetMode === true ? '200 activated' : http + ' ' + body.error?.status)
    assert.deepEqual([...results].sort(), ['200 activated', '400 FAILED_PRECONDITION'])
    return results.join(', ')
  }],
  ['CF-10', 'Exactly one activation audit and linked notification, both flags active, challenge consumed',
    () => verifyState(true, [activation])],
  ['CF-11', 'Lost Mode returns opted-in phone and withholds email', () =>
    allowed(call('getLostPetContact', undefined, { publicId }), (result) => {
      assert.deepEqual(result, { available: true, phoneNumber, emailAddress: null })
    })],
  ['CF-12', 'Adjusted consent withholds phone and returns verified Auth email', async () => {
    await withDb((db) => setDoc(doc(db, 'users', ownerId), {
      allowPhoneDisclosure: false, allowEmailDisclosure: true,
    }, { merge: true }))
    return allowed(call('getLostPetContact', undefined, { publicId }), (result) => {
      assert.deepEqual(result, { available: true, phoneNumber: null, emailAddress: email(ownerId) })
    })
  }],
  ['CF-13', 'Non-owner deactivation receives 403 PERMISSION_DENIED', (_, other) =>
    outcome(call('deactivateLostPetMode', other, { petId }), 403, 'PERMISSION_DENIED')],
  ['CF-14', 'Owner deactivation succeeds', (owner) =>
    allowed(call('deactivateLostPetMode', owner, { petId }), (result) => {
      assert.equal(result.lostPetMode, false)
    })],
  ['CF-15', 'Post-deactivation returns no contact even with email consent enabled', () =>
    allowed(call('getLostPetContact', undefined, { publicId }), privateContact)],
  ['CF-16', 'Consumed fixture code receives 400 FAILED_PRECONDITION after deactivation', (owner) =>
    outcome(call('verifyLostPetOTP', owner, { petId, code: fixtureCode }), 400, 'FAILED_PRECONDITION')],
  ['CF-17', 'Exactly one activation and one deactivation audit with linked notifications and inactive flags',
    () => verifyState(false, [activation, deactivation])],
]

try {
  await check('SETUP', 'Validate demo environment and create synthetic fixtures', async () => {
    await preflight()
    const localSecret = await readFile(new URL('../../functions/.secret.local', import.meta.url), 'utf8')
    assert(localSecret.trim() === 'RESEND_API_KEY=' + dummySecret, 'Expected the local dummy OTP secret')
    process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
    const require = createRequire(new URL('../../functions/package.json', import.meta.url))
    const { initializeApp, deleteApp: dispose } = require('firebase-admin/app')
    const { getAuth } = require('firebase-admin/auth')
    deleteApp = dispose
    adminApp = initializeApp({ projectId })
    auth = getAuth(adminApp)
    env = await initializeTestEnvironment({ projectId, firestore: { host, port: ports.firestore } })
    const password = randomUUID()
    for (const uid of [ownerId, otherId]) {
      await auth.createUser({ uid, email: email(uid), emailVerified: true, password })
      createdUsers.push(uid)
    }
    fixtureWritesStarted = true
    await withDb(async (db) => {
      const batch = writeBatch(db)
      const fixtures = [
        { phoneNumber, allowPhoneDisclosure: true, allowEmailDisclosure: false },
        { ownerId, publicId, lostMode: false, name: 'Synthetic pet' },
        { lostPetMode: false, name: 'Synthetic pet' },
        { petId },
      ]
      for (const [index, data] of fixtures.entries()) batch.set(doc(db, ...fixturePaths[index]), data)
      await batch.commit()
    })
    const tokens = await Promise.all([signIn(ownerId, password), signIn(otherId, password)])

    ownerToken = tokens[0]
    otherToken = tokens[1]
    return 'Verified loopback suite and initialized unique fixture identities'
  })
  for (const [id, expected, operation] of cases) {
    await check(id, expected, () => operation(ownerToken, otherToken))
  }
} catch {
  for (const [id, expected] of cases) {
    if (!rows.some((row) => row.id === id)) {
      rows.push({ id, expected, actual: 'Blocked by previous failure', status: 'SKIP' })
    }
  }
} finally {
  const cleanupErrors = []
  if (fixtureWritesStarted) {
    try {
      await withDb(async (db) => {
        const [audits, notifications] = await Promise.all([
          ownedRecords(db, 'lostPetActivityLogs', 'ownerId'),
          ownedRecords(db, 'notifications', 'userId'),
        ])
        const batch = writeBatch(db)
        for (const path of fixturePaths) batch.delete(doc(db, ...path))
        for (const record of [...audits.docs, ...notifications.docs]) batch.delete(record.ref)
        await batch.commit()
      })
    } catch (error) {
      cleanupErrors.push(error.message)
    }
  }
  for (const uid of createdUsers) {
    try {
      await auth.deleteUser(uid)
    } catch (error) {
      cleanupErrors.push(error.message)
    }
  }
  for (const dispose of [() => env?.cleanup(), () => adminApp && deleteApp(adminApp)]) {
    try {
      await dispose()
    } catch (error) {
      cleanupErrors.push(error.message)
    }
  }
  rows.push({
    id: 'CLEANUP', expected: 'Remove only run-specific fixtures and SDK contexts',
    actual: cleanupErrors.join(' | ') || (fixtureWritesStarted || createdUsers.length ? 'Completed' : 'No fixture writes started'),
    status: cleanupErrors.length ? 'FAIL' : 'PASS',
  })
  await writeFile(new URL('functions-report.json', import.meta.url), JSON.stringify({
    projectId, runId, timestamp: new Date().toISOString(), tests: rows,
  }, null, 2) + '\n')
  console.table(rows)
  process.exitCode = rows.some(({ status }) => status === 'FAIL') ? 1 : 0
}
