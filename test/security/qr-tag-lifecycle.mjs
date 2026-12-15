import assert from 'node:assert/strict'
import { createHash, randomBytes, randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const project = 'demo-pawlink'
const host = '127.0.0.1'
const hub = 'http://' + host + ':4400'
const locator = JSON.parse(await readFile(join(tmpdir(), 'hub-' + project + '.json'), 'utf8'))
const json = async (url, options = {}) => {
  const response = await fetch(url, { ...options, redirect: 'error', signal: AbortSignal.timeout(30_000) })
  return { status: response.status, body: await response.json() }
}
assert(locator.origins.includes(hub))
assert.equal((await json(hub)).body.pid, locator.pid)
const services = (await json(hub + '/emulators')).body
for (const [name, port] of Object.entries({ auth: 9099, firestore: 8080, functions: 5001, storage: 9199 })) {
  assert.equal(services[name].host, host)
  assert.equal(services[name].port, port)
}
for (const key of ['HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'GRPC_PROXY', 'NODE_USE_ENV_PROXY']) {
  delete process.env[key]
  delete process.env[key.toLowerCase()]
}
Object.assign(process.env, {
  FIREBASE_AUTH_EMULATOR_HOST: host + ':9099',
  FIRESTORE_EMULATOR_HOST: host + ':8080',
  FIREBASE_STORAGE_EMULATOR_HOST: host + ':9199',
  STORAGE_EMULATOR_HOST: 'http://' + host + ':9199',
})
const require = createRequire(new URL('../../functions/index.js', import.meta.url))
const { initializeApp, deleteApp } = require('firebase-admin/app')
const { FieldValue, getFirestore, Timestamp } = require('firebase-admin/firestore')
const app = initializeApp({ projectId: project, storageBucket: project + '.appspot.com' })
const auth = require('firebase-admin/auth').getAuth(app)
const storage = require('firebase-admin/storage').getStorage(app).bucket()
const db = getFirestore(app)
const sharp = require('sharp')
const authUrl = 'http://' + host + ':9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo'
const functionsUrl = 'http://' + host + ':5001/' + project + '/asia-southeast1/'
const firestoreUrl = 'http://' + host + ':8080/v1/projects/' + project + '/databases/(default)/documents/'
const users = [], pets = [], documents = new Set(), publicIds = new Set()
const quotaBytes = new Map()
const register = (path) => { documents.add(path); return db.doc(path) }
const keyFor = (...values) => createHash('sha256').update(JSON.stringify(values)).digest('hex')
const post = (url, body, token) => json(url, {
  method: 'POST',
  headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
  body: JSON.stringify(body),
})
const invoke = (name, data, account) => post(functionsUrl + name, { data }, account?.token)
async function succeeds(name, data, account) {
  const result = await invoke(name, data, account)
  assert.equal(result.status, 200, name + ' unexpectedly returned ' + result.body.error?.status)
  return result.body.result
}
async function rejects(name, data, account, expected) {
  const result = await invoke(name, data, account)
  assert.equal(result.body.error?.status, expected, name + ' denial')
}
async function user({ emailVerified = true } = {}) {
  const email = 'qr-lifecycle-' + randomUUID() + '@example.test'
  const password = randomUUID()
  const { uid } = await auth.createUser({ email, password, emailVerified })
  users.push(uid)
  const signed = await post(authUrl, { email, password, returnSecureToken: true })
  assert.equal(signed.status, 200)
  register('lostPetOtpRateLimits/' + uid)
  register('users/' + uid)
  return { uid, email, token: signed.body.idToken }
}
async function pet(owner, { lostMode = false, legacy = true, invalid = false } = {}) {
  const petId = (invalid ? 'pet-recovery-' : 'pet') + randomBytes(12).toString('hex')
  const publicId = 'tag' + randomBytes(invalid ? 5 : 18).toString('hex')
  const fields = { name: 'QR fixture', species: 'Dog', breed: 'Mixed', gender: 'Female' }
  pets.push(petId)
  const ref = register('pets/' + petId)
  const batch = db.batch()
  batch.create(ref, { ...fields, ownerId: owner.uid, lostMode, ...(legacy ? { publicId } : {}) })
  if (legacy) {
    publicIds.add(publicId)
    batch.create(db.doc('publicPetLinks/' + publicId), { petId })
    batch.create(db.doc('publicPets/' + publicId), { ...fields, lostPetMode: lostMode })
  }
  await batch.commit()
  return { petId, publicId, ref }
}
const args = (pet, action, version, confirmedMissing = true) => ({ petId: pet.petId, action, version, confirmedMissing })
async function request(owner, data) {
  const request = await succeeds('requestQrTagOTP', data, owner)
  const key = keyFor(owner.uid, data.petId)
  const mailbox = register('demoQrTagMailbox/' + key)
  const challenge = register('qrTagOtpChallenges/' + key)
  const fixture = (await mailbox.get()).data()
  assert.equal(fixture.requestId, request.requestId)
  assert.match(fixture.code, /^\d{6}$/)
  assert.equal(request.code, undefined)
  return { ...data, requestId: request.requestId, code: fixture.code, mailbox, challenge }
}
const actionData = ({ challenge, mailbox, ...data }) => data
async function elapsed(owner) {
  await db.doc('lostPetOtpRateLimits/' + owner.uid).update({ lastQrRequestedAt: Timestamp.fromMillis(Date.now() - 61_000) })
}
async function publicStatus(id, status) {
  const result = await json(firestoreUrl + 'publicPets/' + id)
  assert.equal(result.status, status)
  return result.body
}
const report = (publicId) => ({ publicId, locationDescription: 'Synthetic QR report location' })
async function draft(publicId, jpeg) {
  const draftKey = randomBytes(32).toString('hex')
  const ref = register('foundPetReportUploadSessions/' + createHash('sha256').update(draftKey).digest('hex'))
  const payload = { draftKey, report: report(publicId), sizes: [jpeg.length] }
  await succeeds('reserveFoundPetPhotos', payload)
  const day = 'foundPetPhotoQuotas/day' + new Date().toISOString().slice(0, 10)
  quotaBytes.set(day, (quotaBytes.get(day) ?? 0) + jpeg.length)
  return { draftKey, ref, payload }
}

try {
  const owner = await user()
  const other = await user()
  const unverified = await user({ emailVerified: false })
  const current = await pet(owner, { lostMode: true })
  const { petId, publicId: oldId, ref } = current
  const blockedWrite = await json(firestoreUrl + 'pets/' + petId + '?updateMask.fieldPaths=qrTagVersion', {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + owner.token },
    body: JSON.stringify({ fields: { qrTagVersion: { integerValue: '999' } } }),
  })
  assert.equal(blockedWrite.status, 403)
  const legacy = await succeeds('ensurePetQRIdentity', { petId }, owner)
  assert.equal(legacy.publicId, oldId)
  // QR public profile reconciliation regression.
const syncArgs = { petId, reconcileOnly: true }
const syncRef = db.doc('publicPets/' + oldId)
const syncBefore = (await ref.get()).data()

const validPhoto =
  'http://127.0.0.1:9199/v0/b/demo-pawlink.appspot.com/o/' +
  encodeURIComponent('pet_photos/' + petId + '/profile.jpg') +
  '?alt=media&v=123'

await ref.update({
  photoUrl: validPhoto + '&token=synthetic-token'
})

// Wait for the existing synchronization trigger to settle.
for (let i = 0; i < 50; i++) {
  if ((await syncRef.get()).get('photoUrl') === validPhoto) break
  await new Promise(resolve => setTimeout(resolve, 200))
}

assert.equal((await syncRef.get()).get('photoUrl'), validPhoto)

// Simulate a legacy public profile with a missing photo.
await syncRef.update({ photoUrl: FieldValue.delete() })

const synced = await succeeds(
  'ensurePetQRIdentity', syncArgs, owner
)

assert.equal(synced.publicId, oldId)
assert.equal((await syncRef.get()).get('photoUrl'), validPhoto)

// Repeated reconciliation must not rewrite unchanged fields.
const beforeWrite = (await syncRef.get()).updateTime

await succeeds('ensurePetQRIdentity', syncArgs, owner)

const afterWrite = (await syncRef.get()).updateTime
assert(beforeWrite.isEqual(afterWrite))

// Existing identifier, version and Lost Pet Mode remain unchanged.
const syncAfter = (await ref.get()).data()

assert.equal(syncAfter.publicId, syncBefore.publicId)
assert.equal(syncAfter.qrTagVersion, syncBefore.qrTagVersion)
assert.equal(syncAfter.lostMode, syncBefore.lostMode)

// Unauthorized reconciliation must fail.
await rejects(
  'ensurePetQRIdentity', syncArgs, other, 'PERMISSION_DENIED'
)

await rejects(
  'ensurePetQRIdentity', syncArgs, undefined, 'UNAUTHENTICATED'
)
// Reconciliation must reject an unverified owner.
const unverifiedPet = await pet(unverified)

await rejects(
  'ensurePetQRIdentity',
  { petId: unverifiedPet.petId, reconcileOnly: true },
  unverified,
  'PERMISSION_DENIED'
)

// Reconciliation must never issue a first QR tag.
const unsyncedPet = await pet(owner, { legacy: false })

await rejects(
  'ensurePetQRIdentity',
  { petId: unsyncedPet.petId, reconcileOnly: true },
  owner,
  'FAILED_PRECONDITION'
)

assert.equal(
  (await unsyncedPet.ref.get()).get('publicId'),
  undefined
)

// Reject a missing or conflicting mapping.
const syncLink = db.doc('publicPetLinks/' + oldId)

await syncLink.delete()

await rejects(
  'ensurePetQRIdentity',
  syncArgs,
  owner,
  'FAILED_PRECONDITION'
)

await syncLink.set({ petId: unsyncedPet.petId })

await rejects(
  'ensurePetQRIdentity',
  syncArgs,
  owner,
  'FAILED_PRECONDITION'
)

await syncLink.set({ petId })

// Invalid photo URL must never be published.
await ref.update({
  photoUrl: 'https://example.test/invalid-photo.jpg'
})

// Allow the existing synchronization trigger to settle.
for (let i = 0; i < 50; i++) {
  if ((await syncRef.get()).get('photoUrl') === undefined) break
  await new Promise(resolve => setTimeout(resolve, 200))
}

assert.equal((await syncRef.get()).get('photoUrl'), undefined)

// Simulate a stale public photo reference.
await syncRef.update({ photoUrl: validPhoto })

await succeeds('ensurePetQRIdentity', syncArgs, owner)

assert.equal((await syncRef.get()).get('photoUrl'), undefined)

console.log(
  'PASS reconciliation rejects unverified owners, first issuance, ' +
  'missing and conflicting mappings, and removes invalid photo references'
)
console.log(
  'PASS QR reconciliation restores missing photo, strips token, ' +
  'preserves QR state, avoids redundant writes and denies unauthorized access'
)
  await rejects('requestQrTagOTP', args(current, 'recover', 0), owner, 'FAILED_PRECONDITION')
  await publicStatus(oldId, 200)
  await rejects('requestQrTagOTP', args(current, 'replace', 0), undefined, 'UNAUTHENTICATED')
  await rejects('applyQrTagAction', args(current, 'replace', 0), undefined, 'UNAUTHENTICATED')
  for (const action of ['replace', 'revoke']) {
    await rejects('requestQrTagOTP', args(current, action, 0), other, 'PERMISSION_DENIED')
    await rejects('requestQrTagOTP', args(current, action, 0), unverified, 'PERMISSION_DENIED')
  }
  await auth.updateUser(other.uid, { disabled: true })
  await rejects('requestQrTagOTP', args(current, 'revoke', 0), other, 'PERMISSION_DENIED')
  await auth.updateUser(other.uid, { disabled: false })
  await rejects('requestQrTagOTP', args(current, 'revoke', 0, false), owner, 'FAILED_PRECONDITION')
  await db.doc('users/' + owner.uid).set({ allowPhoneDisclosure: true, allowEmailDisclosure: false, phoneNumber: '+60123456789' })
  await register('pets/' + petId + '/vaccinations/fixture').set({ label: 'Retained vaccination' })
  await register('reminders/qr-' + petId).set({ petId, ownerId: owner.uid, title: 'Retained reminder' })

  const accepted = await succeeds('submitFoundPetReport', report(oldId))
  const jpeg = await sharp({ create: { width: 12, height: 12, channels: 3, background: '#efaaa1' } }).jpeg().toBuffer()
  const media = await draft(oldId, jpeg)
  await succeeds('uploadFoundPetPhoto', { draftKey: media.draftKey, index: 0, image: jpeg.toString('base64') })
  const acceptedMedia = await succeeds('finalizeFoundPetPhotos', { draftKey: media.draftKey })
  assert(acceptedMedia.reportId)
  const outstanding = await draft(oldId, jpeg)
  await succeeds('uploadFoundPetPhoto', { draftKey: outstanding.draftKey, index: 0, image: jpeg.toString('base64') })

  const expires = await request(owner, args(current, 'replace', 0))
  const blockedMailbox = await json(firestoreUrl + expires.mailbox.path, {
    headers: { Authorization: 'Bearer ' + owner.token },
  })
  assert.equal(blockedMailbox.status, 403)
  await rejects('applyQrTagAction', actionData(expires), other, 'PERMISSION_DENIED')
  await rejects('requestQrTagOTP', args(current, 'revoke', 0), owner, 'RESOURCE_EXHAUSTED')
  await rejects('applyQrTagAction', { ...actionData(expires), action: 'revoke' }, owner, 'FAILED_PRECONDITION')
  const differentCode = expires.code === '000000' ? '000001' : '000000'
  await rejects('applyQrTagAction', { ...actionData(expires), code: differentCode }, owner, 'PERMISSION_DENIED')
  assert.equal((await expires.challenge.get()).get('attempts'), 1)
  await expires.challenge.update({ expiresAt: Timestamp.fromMillis(Date.now() - 1) })
  await rejects('applyQrTagAction', actionData(expires), owner, 'FAILED_PRECONDITION')
  await elapsed(owner)

  const replacement = await request(owner, args(current, 'replace', 0))
  const originalLink = db.doc('publicPetLinks/' + oldId)
  await originalLink.update({ petId: 'syntheticConflictingPet' })
  await rejects('applyQrTagAction', actionData(replacement), owner, 'FAILED_PRECONDITION')
  assert.equal((await ref.get()).get('publicId'), oldId)
  assert((await replacement.challenge.get()).exists)
  await publicStatus(oldId, 200)
  await originalLink.update({ petId })

  const duplicates = await Promise.all(Array.from({ length: 2 }, () => invoke('applyQrTagAction', actionData(replacement), owner)))
  assert.equal(duplicates.filter(({ status }) => status === 200).length, 1)
  assert(duplicates.some(({ body }) => body.error?.status === 'ABORTED'))
  const newId = (await ref.get()).get('publicId')
  publicIds.add(newId)
  assert.notEqual(newId, oldId)
  assert.match(newId, /^[a-f0-9]{48}$/)
  await rejects('applyQrTagAction', actionData(replacement), owner, 'ABORTED')
  assert(!(await replacement.mailbox.get()).exists)
  console.log('PASS verified owner, cooldown, wrong action, incorrect and expired codes, conflict rollback and single-use replace')

  await publicStatus(oldId, 404)
  const replacementProfile = await publicStatus(newId, 200)
  assert.equal(replacementProfile.fields.lostPetMode.booleanValue, true)
  assert.equal(replacementProfile.fields.ownerId, undefined)
  await rejects('getLostPetContact', { publicId: oldId }, undefined, 'NOT_FOUND')
  const contact = await succeeds('getLostPetContact', { publicId: newId })
  assert.equal(contact.phoneNumber, '+60123456789')
  assert.equal(contact.emailAddress, null)
  await rejects('submitFoundPetReport', report(oldId), undefined, 'NOT_FOUND')
  await rejects('reserveFoundPetPhotos', outstanding.payload, undefined, 'FAILED_PRECONDITION')
  await rejects('finalizeFoundPetPhotos', { draftKey: outstanding.draftKey }, undefined, 'FAILED_PRECONDITION')
  await rejects('reserveFoundPetPhotos', { ...outstanding.payload, draftKey: randomBytes(32).toString('hex') }, undefined, 'FAILED_PRECONDITION')
  assert((await db.doc('foundPetReports/' + accepted.reportId).get()).exists)
  assert((await succeeds('readFoundPetPhoto', { reportId: acceptedMedia.reportId, attachmentId: 'slot0' }, owner)).image)
  assert((await db.doc('reminders/qr-' + petId).get()).exists)
  assert((await ref.collection('vaccinations').doc('fixture').get()).exists)
  assert.equal((await ref.get()).get('ownerId'), owner.uid)
  console.log('PASS old public tag, contact, text and media denial, existing report/media and pet history preserved')

  await elapsed(owner)
  const superseded = await request(owner, args(current, 'replace', 1))
  await elapsed(owner)
  const revoke = await request(owner, args(current, 'revoke', 1))
 const race = await Promise.all([
  invoke('applyQrTagAction', actionData(superseded), owner),
  invoke('applyQrTagAction', actionData(revoke), owner),
  invoke('ensurePetQRIdentity', {
    petId,
    reconcileOnly: true,
  }, owner),
])
  assert.notEqual(race[0].status, 200)
  assert.equal(race[1].status, 200)
  // Reconciliation may succeed before revocation,
// or be rejected after revocation.
if (race[2].status === 200) {
  assert.equal(race[2].body.result.publicId, newId)
} else {
  assert.equal(
    race[2].body.error?.status,
    'FAILED_PRECONDITION'
  )
}

// Revocation must remain effective regardless of request order.
const finalQrState = await ref.get()

assert.equal(finalQrState.get('publicId'), undefined)
assert.equal(finalQrState.get('qrTagVersion'), 2)
assert.equal(finalQrState.get('lostMode'), true)

assert.equal(
  (await db.doc('publicPets/' + newId).get()).exists,
  false
)

assert.equal(
  (await db.doc('publicPetLinks/' + newId).get()).exists,
  false
)

assert(
  (await db.doc('revokedPetQrTags/' + keyFor(newId)).get()).exists
)

console.log(
  'PASS concurrent reconciliation and revocation preserve retired tag protection'
)
  assert.equal((await ref.get()).get('publicId'), undefined)
  assert.equal((await ref.get()).get('lostMode'), true)
  await publicStatus(newId, 404)
  await rejects('ensurePetQRIdentity', { petId }, owner, 'FAILED_PRECONDITION')
  await rejects(
  'ensurePetQRIdentity',
  { petId, reconcileOnly: true },
  owner,
  'FAILED_PRECONDITION'
)

assert.equal((await ref.get()).get('publicId'), undefined)
await publicStatus(newId, 404)

console.log('PASS reconciliation cannot reactivate a revoked QR tag')
  await succeeds('deactivateLostPetMode', { petId }, owner)
  assert.equal((await ref.get()).get('lostMode'), false)

  await elapsed(owner)
  const issue = await request(owner, args(current, 'issue', 2, false))
  await succeeds('applyQrTagAction', actionData(issue), owner)
  const issuedId = (await ref.get()).get('publicId')
  publicIds.add(issuedId)
  assert(new Set([oldId, newId, issuedId]).size === 3)
  assert.equal((await ref.get()).get('qrTagVersion'), 3)
  await publicStatus(issuedId, 200)
  assert.equal((await succeeds('getLostPetContact', { publicId: issuedId })).available, false)
  const audit = await db.collection('lostPetActivityLogs').where('petId', '==', petId).get()
  assert.deepEqual(audit.docs.map(d => d.get('action')).sort(), [
    'LOST_MODE_DEACTIVATED', 'QR_TAG_ISSUED', 'QR_TAG_REPLACED', 'QR_TAG_REVOKED',
  ])
  for (const entry of audit.docs.filter(d => d.get('action').startsWith('QR_'))) {
    assert.equal(entry.get('ownerId'), owner.uid)
    assert.equal(entry.get('publicId'), undefined)
    assert.equal(entry.get('code'), undefined)
    assert.equal(entry.get('otpHash'), undefined)
    assert(entry.get('createdAt') instanceof Timestamp)
  }
  assert((await db.doc('revokedPetQrTags/' + keyFor(oldId)).get()).exists)
  assert((await db.doc('revokedPetQrTags/' + keyFor(newId)).get()).exists)
  await succeeds('cancelFoundPetPhotos', { draftKey: outstanding.draftKey })
  console.log('PASS concurrent replace/revoke, revoked tag legacy issuance blocked, deactivate while revoked, issuance and audit')

  const normal = await pet(other)
  const pending = await request(other, args(normal, 'replace', 0, false))
  await normal.ref.update({ lostMode: true })
  await rejects('applyQrTagAction', { ...actionData(pending), confirmedMissing: true }, other, 'FAILED_PRECONDITION')
  await normal.ref.update({ deletionStatus: 'deleting' })
  await rejects('applyQrTagAction', actionData(pending), other, 'FAILED_PRECONDITION')
  assert.equal((await normal.ref.get()).get('publicId'), normal.publicId)
  const fresh = await pet(other, { legacy: false })
  const first = await succeeds('ensurePetQRIdentity', { petId: fresh.petId }, other)
  publicIds.add(first.publicId)
  assert.equal((await fresh.ref.get()).get('qrTagVersion'), 1)
  await publicStatus(first.publicId, 200)
  console.log('PASS changed Lost Mode state and deletion block stale OTP, first issuance compatible')

  const recoveryOwner = await user()
  const invalid = await pet(recoveryOwner, { lostMode: true, invalid: true })
  await rejects('ensurePetQRIdentity', { petId: invalid.petId }, recoveryOwner, 'FAILED_PRECONDITION')
  await rejects('requestQrTagOTP', args(invalid, 'recover', 0), other, 'PERMISSION_DENIED')
  await rejects('requestQrTagOTP', args(invalid, 'recover', 0, false), recoveryOwner, 'FAILED_PRECONDITION')
  const recovery = await request(recoveryOwner, args(invalid, 'recover', 0))
  const badLink = db.doc('publicPetLinks/' + invalid.publicId)
  await badLink.update({ petId })
  await rejects('applyQrTagAction', actionData(recovery), recoveryOwner, 'FAILED_PRECONDITION')
  assert.equal((await invalid.ref.get()).get('publicId'), invalid.publicId)
  await badLink.update({ petId: invalid.petId })
  await succeeds('applyQrTagAction', actionData(recovery), recoveryOwner)
  const recovered = (await invalid.ref.get()).data()
  publicIds.add(recovered.publicId)
  assert.match(recovered.publicId, /^[a-f0-9]{48}$/)
  assert.equal(recovered.ownerId, recoveryOwner.uid)
  assert.equal(recovered.lostMode, true)
  await publicStatus(invalid.publicId, 404)
  await publicStatus(recovered.publicId, 200)
  assert.equal((await succeeds('getLostPetContact', { publicId: recovered.publicId })).available, false)
  await succeeds('submitFoundPetReport', report(recovered.publicId))
  const recoveredDraft = await draft(recovered.publicId, jpeg)
  await succeeds('cancelFoundPetPhotos', { draftKey: recoveredDraft.draftKey })
  assert((await db.doc('revokedPetQrTags/' + keyFor(invalid.publicId)).get()).exists)
  console.log('PASS invalid legacy tag recovery is owner- and OTP-bound, and preserves the existing pet')
} finally {
  for (const petId of pets) {
    for (const collection of ['foundPetReports', 'notifications', 'lostPetActivityLogs', 'foundPetReportUploadSessions']) {
      const matches = await db.collection(collection).where('petId', '==', petId).get()
      for (const doc of matches.docs) {
        documents.add(doc.ref.path)
        if (collection === 'foundPetReports') documents.add('foundPetReportPhotoBindings/' + doc.id)
      }
    }
    documents.add('foundPetPhotoQuotas/pet' + petId)
    await storage.deleteFiles({ prefix: 'found_report_media/' + petId + '/', force: true })
  }
  for (const id of publicIds) {
    for (const collection of ['publicPets', 'publicPetLinks']) documents.add(collection + '/' + id)
    documents.add('revokedPetQrTags/' + keyFor(id))
    documents.add('foundPetReportRateLimits/' + id + '_local-emulator')
  }
  const batch = db.batch()
  for (const path of documents) batch.delete(db.doc(path))
  for (const [path, bytes] of quotaBytes) batch.update(db.doc(path), { bytes: FieldValue.increment(-bytes) })
  await batch.commit()
  await Promise.all(users.map(uid => auth.deleteUser(uid)))
  await deleteApp(app)
}
