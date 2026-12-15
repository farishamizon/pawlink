import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing'
import { doc, getDocFromServer, setDoc, Timestamp, writeBatch } from 'firebase/firestore'

const projectId = 'demo-pawlink'
const host = '127.0.0.1'
const ports = { auth: 9099, firestore: 8080, functions: 5001, storage: 9199 }
const region = 'asia-southeast1'
const runId = '000admin' + randomUUID().replaceAll('-', '')
const ownerId = runId + 'owner'
const adminId = runId + 'admin'
const petId = runId + 'pet00'
const publicId = runId + 'public'
const email = (uid) => uid + '@example.test'
const callableNames = new Set(['adminOverview', 'adminListRecords', 'ensurePetQRIdentity'])
const fixtures = [
  ...Array.from({ length: 21 }, (_, index) => [
    'pets', runId + 'pet' + String(index).padStart(2, '0'),
    { name: 'Synthetic pet', species: 'Cat', breed: 'Domestic Shorthair', gender: 'Female',
      ownerId, lostMode: index === 0, privateContact: 'not-for-export', publicId },
  ]),
  ['publicPets', publicId, { name: 'Synthetic pet', lostPetMode: true }],
  ['publicPetLinks', publicId, { petId }],
  ['lostPetActivityLogs', runId, {
    action: 'LOST_MODE_ACTIVATED', petId, ownerId, createdAt: Timestamp.now(),
    otpHash: 'not-for-export',
  }],
  ['lostPetOtpChallenges', runId, { otp: 'not-for-export' }],
  ['deviceTokens', runId, { token: 'not-for-export' }],
  ['foundPetReports', runId, { ownerId, finderPhone: 'not-for-export' }],
  ['users', ownerId, null],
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

async function expectCall(name, token, data, http, code) {
  const reply = await call(name, token, data)
  assert.equal(reply.http, http, name + ' returned ' + reply.body.error?.status)
  if (code) assert.equal(reply.body.error?.status, code)
  return reply.body.result
}

async function denyBoth(token, http, code) {
  await expectCall('adminOverview', token, {}, http, code)
  await expectCall('adminListRecords', token, { section: 'pets' }, http, code)
}

function keys(object, allowed) {
  assert.deepEqual(Object.keys(object).sort(), [...allowed].sort())
}

let env
let app
let disposeApp
let auth
let seeded = false
const createdUsers = []
const failures = []
let passed = 0

async function check(id, action) {
  try {
    await action()
    passed++
    console.log(id + ' PASS')
  } catch (error) {
    failures.push(id)
    console.error(id + ' FAIL: ' + error.message)
  }
}

try {
  await preflight()
  process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
  const require = createRequire(new URL('../../functions/package.json', import.meta.url))
  const { initializeApp, deleteApp } = require('firebase-admin/app')
  const { getAuth } = require('firebase-admin/auth')
  app = initializeApp({ projectId })
  disposeApp = deleteApp
  auth = getAuth(app)
  env = await initializeTestEnvironment({ projectId, firestore: { host, port: ports.firestore } })
  const password = randomUUID()
  for (const uid of [ownerId, adminId]) {
    await auth.createUser({ uid, email: email(uid), password, emailVerified: true })
    createdUsers.push(uid)
  }
  await auth.setCustomUserClaims(adminId, { admin: true })
  const [ownerToken, adminToken] = await Promise.all([
    signIn(ownerId, password), signIn(adminId, password),
  ])
  seeded = true
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore()
    const batch = writeBatch(db)
    for (const [path, id, data] of fixtures) {
      if (data) batch.set(doc(db, path, id), data)
    }
    await batch.commit()
  })
  const owner = env.authenticatedContext(ownerId).firestore()
  const anonymous = env.unauthenticatedContext().firestore()
  const adminClient = env.authenticatedContext(adminId, { admin: true }).firestore()

  await check('ADMIN-01 anonymous endpoint access denied', () => denyBoth(undefined, 401, 'UNAUTHENTICATED'))
  await check('ADMIN-02 ordinary account denied', () => denyBoth(ownerToken, 403, 'PERMISSION_DENIED'))
  await check('ADMIN-03 client-written role fields do not authorize', async () => {
    await assertSucceeds(setDoc(doc(owner, 'users', ownerId), {
      fullName: 'Synthetic account', createdAt: Timestamp.now(),
      admin: true, role: 'admin', email: 'not-for-export', phoneNumber: 'not-for-export',
    }))
    await denyBoth(ownerToken, 403, 'PERMISSION_DENIED')
  })
  await check('ADMIN-04 authorized insights and field allowlists', async () => {
    const overview = await expectCall('adminOverview', adminToken, {}, 200)
    keys(overview, ['userProfiles', 'pets', 'lostPets', 'securityEvents'])
    assert(overview.userProfiles > 0 && overview.pets >= 21 && overview.lostPets > 0 &&
      overview.securityEvents > 0)
    const sections = {
      users: [ownerId, ['id', 'name', 'createdAt']],
      pets: [petId, ['id', 'name', 'species', 'breed', 'lostMode']],
      lostPets: [petId, ['id', 'name', 'species', 'breed', 'lostMode']],
      securityLogs: [runId, ['id', 'action', 'petId', 'createdAt']],
    }
    for (const [section, [id, fields]] of Object.entries(sections)) {
      const page = await expectCall('adminListRecords', adminToken, { section }, 200)
      keys(page, ['rows', 'nextCursor'])
      assert(page.rows.some((row) => row.id === id), 'Synthetic record missing in ' + section)
      assert(page.rows.length <= 20)
      for (const row of page.rows) keys(row, fields)
      assert(!JSON.stringify(page).includes('not-for-export'))
    }
  })
  await check('ADMIN-05 bounded pages and invalid inputs', async () => {
    const first = await expectCall('adminListRecords', adminToken, { section: 'pets' }, 200)
    assert.equal(first.rows.length, 20)
    assert(first.nextCursor)
    const next = await expectCall('adminListRecords', adminToken, {
      section: 'pets', cursor: first.nextCursor,
    }, 200)
    assert(next.rows.length > 0 && next.rows.length <= 20)
    assert(!next.rows.some((row) => first.rows.some((entry) => entry.id === row.id)))
    await expectCall('adminListRecords', adminToken, { section: 'deviceTokens' }, 400, 'INVALID_ARGUMENT')
    await expectCall('adminListRecords', adminToken, { section: 'pets', cursor: 'a/b' }, 400, 'INVALID_ARGUMENT')
  })
  await check('ADMIN-06 direct private reads still denied', async () => {
    for (const [path, id] of [
      ['lostPetActivityLogs', runId], ['lostPetOtpChallenges', runId],
      ['deviceTokens', runId], ['publicPetLinks', publicId],
    ]) {
      for (const db of [owner, anonymous, adminClient]) {
        await assertFails(getDocFromServer(doc(db, path, id)))
      }
    }
    for (const db of [anonymous, adminClient]) {
      await assertFails(getDocFromServer(doc(db, 'foundPetReports', runId)))
      await assertFails(getDocFromServer(doc(db, 'pets', petId)))
    }
  })
  await check('ADMIN-07 owner and public QR reads preserved', async () => {
    const identity = await expectCall('ensurePetQRIdentity', ownerToken, { petId }, 200)
    assert.equal(identity.publicId, publicId)
    const pet = await assertSucceeds(getDocFromServer(doc(owner, 'pets', petId)))
    assert.equal(pet.get('publicId'), publicId)
    const publicPet = await assertSucceeds(getDocFromServer(doc(anonymous, 'publicPets', publicId)))
    assert.equal(publicPet.get('name'), 'Synthetic pet')
  })
  await check('ADMIN-08 removed claim rejects previously issued admin token', async () => {
    await auth.setCustomUserClaims(adminId, null)
    await denyBoth(adminToken, 403, 'PERMISSION_DENIED')
  })
  await check('ADMIN-09 disabled account rejects previously issued admin token', async () => {
    await auth.setCustomUserClaims(adminId, { admin: true })
    const enabledToken = await signIn(adminId, password)
    await auth.updateUser(adminId, { disabled: true })
    await denyBoth(enabledToken, 403, 'PERMISSION_DENIED')
  })
} catch (error) {
  failures.push('SETUP')
  console.error('SETUP FAIL: ' + error.message)
} finally {
  await check('CLEANUP synthetic data and SDK contexts', async () => {
    const cleanup = [
      ...createdUsers.map((uid) => auth.deleteUser(uid)),
      ...(seeded ? [env.withSecurityRulesDisabled(async (context) => {
        const db = context.firestore()
        const batch = writeBatch(db)
        for (const [path, id] of fixtures) batch.delete(doc(db, path, id))
        await batch.commit()
      })] : []),
    ]
    const results = await Promise.allSettled(cleanup)
    if (env) await env.cleanup()
    if (app) await disposeApp(app)
    const rejected = results.find((result) => result.status === 'rejected')
    if (rejected) throw rejected.reason
  })
  console.log(passed + ' checks passed, ' + failures.length + ' failed (including lifecycle checks)')
  process.exitCode = failures.length ? 1 : 0
}
