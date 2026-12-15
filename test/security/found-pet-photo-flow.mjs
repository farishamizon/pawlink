import assert from 'node:assert/strict'
import { createHash, randomBytes, randomUUID } from 'node:crypto'
import { execFileSync } from 'node:child_process'
import { mkdtemp, readFile, rm } from 'node:fs/promises'
import http from 'node:http'
import { createRequire } from 'node:module'
import { tmpdir } from 'node:os'
import { basename, dirname, join, resolve } from 'node:path'

const project = 'demo-pawlink'
const host = '127.0.0.1'
const hub = 'http://' + host + ':4400'
const response = async (url, options) => {
  const result = await fetch(url, { ...options, redirect: 'error', signal: AbortSignal.timeout(65000) })
  return { status: result.status, body: await result.json() }
}
const locator = JSON.parse(await readFile(join(tmpdir(), 'hub-' + project + '.json'), 'utf8'))
const identity = (await response(hub)).body
assert(locator.origins.includes(hub))
assert.equal(identity.pid, locator.pid)
assert.deepEqual(identity.origins, locator.origins)
const services = (await response(hub + '/emulators')).body
for (const [name, port] of Object.entries({ auth: 9099, firestore: 8080, storage: 9199, functions: 5001 })) {
  assert.equal(services[name].host, host)
  assert.equal(services[name].port, port)
}
for (const name of ['HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'GRPC_PROXY', 'NODE_USE_ENV_PROXY']) {
  delete process.env[name]
  delete process.env[name.toLowerCase()]
}
Object.assign(process.env, {
  FIREBASE_AUTH_EMULATOR_HOST: host + ':9099',
  FIRESTORE_EMULATOR_HOST: host + ':8080',
  FIREBASE_STORAGE_EMULATOR_HOST: host + ':9199',
  STORAGE_EMULATOR_HOST: 'http://' + host + ':9199',
})
const require = createRequire(new URL('../../functions/index.js', import.meta.url))
const { initializeApp, deleteApp } = require('firebase-admin/app')
const { getFirestore, Timestamp } = require('firebase-admin/firestore')
const app = initializeApp({ projectId: project, storageBucket: project + '.appspot.com' })
const auth = require('firebase-admin/auth').getAuth(app)
const bucket = require('firebase-admin/storage').getStorage(app).bucket()
const db = getFirestore(app)
const sharp = require('sharp')
const root = 'http://' + host + ':5001/' + project + '/asia-southeast1/'
const users = []
const pets = []
const drafts = []
const withVideo = process.argv.includes('--video')
let videoTemp

function post(url, data, token) {
  return response(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
    body: JSON.stringify(data),
  })
}
async function invoke(name, data, { token, error } = {}) {
  const result = await post(root + name, { data }, token)
  if (error) {
    assert.equal(result.body.error?.status, error, name + ': ' + JSON.stringify(result.body))
    return
  }
  assert.equal(result.status, 200, name + ': ' + JSON.stringify(result.body).slice(0, 500))
  return result.body.result
}
async function user(role, admin = false) {
  const email = role + randomUUID() + '@example.test'
  const password = randomUUID()
  const { uid } = await auth.createUser({ email, password, emailVerified: true })
  users.push(uid)
  if (admin) await auth.setCustomUserClaims(uid, { admin: true })
  const signed = await post('http://' + host + ':9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo', { email, password })
  assert.equal(signed.status, 200)
  assert.equal(signed.body.localId, uid)
  return { uid, token: signed.body.idToken }
}
async function pet(uid, lostMode = true) {
  const petId = 'pet' + randomBytes(12).toString('hex')
  const publicId = 'public' + randomBytes(16).toString('hex')
  const ref = db.doc('pets/' + petId)
  const publicRef = db.doc('publicPets/' + publicId)
  pets.push({ petId, publicId, ref, publicRef })
  const batch = db.batch()
  batch.create(ref, { ownerId: uid, publicId, name: 'Photo test pet', lostMode })
  batch.create(publicRef, { name: 'Photo test pet', lostPetMode: lostMode })
  batch.create(db.doc('publicPetLinks/' + publicId), { petId })
  await batch.commit()
  return { petId, publicId, ref, publicRef }
}
async function reserve(pet, sizes, error, videoSize) {
  const key = randomBytes(32).toString('hex')
  const ref = db.doc('foundPetReportUploadSessions/' + createHash('sha256').update(key).digest('hex'))
  const data = { draftKey: key, report: { publicId: pet.publicId, locationDescription: 'Synthetic location' }, sizes, videoSize }
  drafts.push(ref)
  await invoke('reserveFoundPetPhotos', data, { error })
  return { key, ref, data }
}
const upload = (draft, bytes, error, index = 0) => invoke(
  'uploadFoundPetPhoto', { draftKey: draft.key, index, image: bytes.toString('base64') }, { error },
)
const finalize = (draft, error) => invoke('finalizeFoundPetPhotos', { draftKey: draft.key }, { error })
const cancel = draft => invoke('cancelFoundPetPhotos', { draftKey: draft.key })
function object(pet, reportId, slot = 0) {
  return bucket.file('found_report_media/' + pet.petId + '/' + reportId + '/slot' + slot + (slot === 3 ? '.mp4' : '.jpg'))
}

function uploadClip(draft, bytes, error) {
  return invoke('uploadFoundPetVideo', { draftKey: draft.key, video: bytes.toString('base64') }, { error })
}

async function interruptClip(draft) {
  await new Promise((done, reject) => {
    const request = http.request(root + 'uploadFoundPetVideo', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
    })
    request.on('error', error => error.code === 'ECONNRESET' ? done() : reject(error))
    request.write('{"data":{"draftKey":"' + draft.key + '","video":"AAAA', () => request.destroy())
    request.on('close', done)
  })
}

async function sampleClip(name, duration) {
  const file = join(videoTemp, name + '.mp4')
  execFileSync(resolve('.firebase/local-video/local-video-job.exe'), [
    'ffmpeg', '-v', 'error', '-nostdin', '-f', 'lavfi', '-i', 'color=c=green:s=160x120:r=15',
    '-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000',
    '-t', String(duration), '-metadata', 'title=Private test metadata',
    '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-n', file,
  ], { timeout: 27000, windowsHide: true })
  return readFile(file)
}
async function waitUntilDeleted(file) {
  for (let attempt = 0; attempt < 25; attempt++) {
    if (!(await file.exists())[0]) return
    await new Promise(resolve => setTimeout(resolve, 500))
  }
  assert.fail('Photo was not cleaned up: ' + file.name)
}

try {
  const owner = await user('owner')
  const other = await user('other')
  const admin = await user('admin', true)
  const jpeg = await sharp({
    create: { width: 24, height: 16, channels: 3, background: '#f08080' },
  }).withExif({ IFD0: { Artist: 'Should be removed' } }).jpeg().toBuffer()
  assert((await sharp(jpeg).metadata()).exif)
  const png = await sharp(jpeg).png().toBuffer()
  const webp = await sharp(jpeg).webp().toBuffer()
  await reserve(await pet(owner.uid, false), [jpeg.length], 'FAILED_PRECONDITION')
  console.log('PASS Normal Mode rejects reservations')

  const lost = await pet(owner.uid)
  const photos = [jpeg, png, webp]
  const draft = await reserve(lost, photos.map(bytes => bytes.length))
  await invoke('reserveFoundPetPhotos', draft.data)
  await invoke('reserveFoundPetPhotos', { ...draft.data, sizes: [jpeg.length] }, { error: 'ALREADY_EXISTS' })
  await finalize(draft, 'FAILED_PRECONDITION')
  for (const [index, bytes] of photos.entries()) await upload(draft, bytes, undefined, index)
  await upload(draft, jpeg)
  const [published, repeated] = await Promise.all([finalize(draft), finalize(draft)])
  assert.equal(published.reportId, repeated.reportId)
  assert.equal((await invoke('reserveFoundPetPhotos', draft.data)).committedReportId, published.reportId)
  const report = await db.doc('foundPetReports/' + published.reportId).get()
  assert.equal(report.get('ownerId'), owner.uid)
  assert.equal(report.get('attachments').length, 3)
  assert.equal((await db.collection('foundPetReports').where('petId', '==', lost.petId).get()).size, 1)
  const alerts = await db.collection('notifications').where('reportId', '==', published.reportId).get()
  assert.equal(alerts.size, 1)
  assert.equal(alerts.docs[0].id, 'found_report_' + published.reportId)
  const photo = { reportId: published.reportId, attachmentId: 'slot0' }
  const read = await invoke('readFoundPetPhoto', photo, { token: owner.token })
  const decoded = await sharp(Buffer.from(read.image, 'base64')).metadata()
  assert.equal(decoded.format, 'jpeg')
  assert.equal(decoded.width, 24)
  assert.equal(decoded.exif, undefined)
  await invoke('readFoundPetPhoto', photo, { error: 'UNAUTHENTICATED' })
  await invoke('readFoundPetPhoto', photo, { error: 'PERMISSION_DENIED', token: other.token })
  await invoke('readFoundPetPhoto', photo, { error: 'PERMISSION_DENIED', token: admin.token })
  const stored = object(lost, published.reportId)
  const [metadata] = await stored.getMetadata()
  assert(!metadata.metadata?.firebaseStorageDownloadTokens)
  const storageUrl = 'http://' + host + ':9199/v0/b/' + bucket.name + '/o/' + encodeURIComponent(stored.name) + '?alt=media'
  assert.equal((await response(storageUrl)).status, 403)
  await lost.ref.update({ ownerId: other.uid })
  await invoke('readFoundPetPhoto', photo, { error: 'PERMISSION_DENIED', token: owner.token })
  await report.ref.delete()
  await waitUntilDeleted(stored)
  console.log('PASS three photos publish once, notification is stable, owner retrieval strips EXIF, and deleted reports are cleaned')

  const malformed = Buffer.from([255, 216, 255, 0, 1, 2, 3, 4])
  const badPet = await pet(owner.uid)
  await reserve(badPet, [5_000_001], 'INVALID_ARGUMENT')
  const invalid = await reserve(badPet, [jpeg.length, malformed.length])
  const invalidId = (await invalid.ref.get()).get('reportId')
  await upload(invalid, jpeg)
  await upload(invalid, Buffer.alloc(5_000_001), 'INVALID_ARGUMENT')
  await upload(invalid, malformed, 'INVALID_ARGUMENT', 1)
  await finalize(invalid, 'FAILED_PRECONDITION')
  await waitUntilDeleted(object(badPet, invalidId))
  console.log('PASS malformed and oversized photos are rejected, and rejection cleans previously uploaded objects')

  const stalePet = await pet(owner.uid)
  const stale = await reserve(stalePet, [jpeg.length])
  await upload(stale, jpeg)
  await stalePet.ref.update({ lostMode: false })
  await stalePet.publicRef.update({ lostPetMode: false })
  await finalize(stale, 'FAILED_PRECONDITION')
  await stalePet.ref.update({ lostMode: true })
  await stalePet.publicRef.update({ lostPetMode: true })
  await finalize(stale, 'FAILED_PRECONDITION')
  const staleId = (await stale.ref.get()).get('reportId')
  await cancel(stale)
  await waitUntilDeleted(object(stalePet, staleId))
  const late = object(stalePet, staleId)
  await late.save(jpeg, { resumable: false, contentType: 'image/jpeg' })
  await waitUntilDeleted(late)
  console.log('PASS deactivation and reactivation invalidate the original draft; cancellation cleans it')

  const deletedPet = await pet(owner.uid)
  const deleted = await reserve(deletedPet, [jpeg.length])
  await upload(deleted, jpeg)
  const deletedId = (await deleted.ref.get()).get('reportId')
  await deletedPet.ref.update({ deletionStatus: 'deleting' })
  await finalize(deleted, 'FAILED_PRECONDITION')
  await deletedPet.ref.delete()
  await waitUntilDeleted(object(deletedPet, deletedId))
  console.log('PASS pet deletion prevents publication and removes draft media')

  const expiredPet = await pet(owner.uid)
  const expired = await reserve(expiredPet, [jpeg.length])
  await upload(expired, jpeg)
  const expiredId = (await expired.ref.get()).get('reportId')
  const past = Timestamp.fromMillis(Date.now() - 1000)
  await expired.ref.update({ uploadExpiresAt: past, expiresAt: past, cleanupAt: past })
  await upload(expired, jpeg, 'FAILED_PRECONDITION')
  await finalize(expired, 'FAILED_PRECONDITION')
  await invoke('sweepFoundPetPhotos', {}, { token: owner.token, error: 'PERMISSION_DENIED' })
  await invoke('sweepFoundPetPhotos', {}, { token: admin.token })
  await waitUntilDeleted(object(expiredPet, expiredId))
  console.log('PASS expired permissions deny and an authorized sweep cleans abandoned media')

  const limitedPet = await pet(owner.uid)
  await reserve(limitedPet, [jpeg.length])
  await reserve(limitedPet, [jpeg.length])
  await reserve(limitedPet, [jpeg.length], 'RESOURCE_EXHAUSTED')
  console.log('PASS independent active-draft quota limits signed-out reservations')

  if (withVideo) {
    assert.equal((await invoke('foundPetVideoAvailability', {})).enabled, true)
    videoTemp = await mkdtemp(join(tmpdir(), 'pawlink-video-test-'))
    const clip = await sampleClip('valid', 2)
    const atLimit = await sampleClip('exact-limit', 30)
    const tooLong = await sampleClip('too-long', 31)
    const invalidClip = Buffer.from('0000ftypnot-a-video')
    const normalPet = await pet(owner.uid, false)
    await reserve(normalPet, [], 'FAILED_PRECONDITION', clip.length)
    const combinedPet = await pet(owner.uid)
    const combined = await reserve(combinedPet, [jpeg.length], undefined, clip.length)
    await interruptClip(combined)
    assert.equal((await combined.ref.get()).get('slots').find(slot => slot.id === 'slot3').state, 'empty')
    await finalize(combined, 'FAILED_PRECONDITION')
    await upload(combined, jpeg)
    await uploadClip(combined, clip)
    await uploadClip(combined, clip)
    const published = await Promise.all([finalize(combined), finalize(combined)])
    const reportId = published[0].reportId
    assert.equal(published[1].reportId, reportId)
    assert.equal((await db.collection('foundPetReports').where('petId', '==', combinedPet.petId).get()).size, 1)
    assert.deepEqual((await db.collection('notifications').where('reportId', '==', reportId).get()).docs.map(x => x.id),
      ['found_report_' + reportId])
    const report = await db.doc('foundPetReports/' + reportId).get()
    const manifest = report.get('attachments')
    assert.deepEqual(manifest.map(item => item.kind), ['photo', 'video'])
    // AAC encoding can add a few milliseconds of packet padding.
    assert(manifest[1].durationMs >= 2000 && manifest[1].durationMs <= 2050)
    const reference = { reportId, attachmentId: 'slot3' }
    const playback = Buffer.from((await invoke('readFoundPetVideo', reference, { token: owner.token })).video, 'base64')
    assert.equal(playback.toString('ascii', 4, 8), 'ftyp')
    assert.equal(playback.length, manifest[1].bytes)
    assert(!playback.includes('Private test metadata'))
    await invoke('readFoundPetVideo', reference, { error: 'UNAUTHENTICATED' })
    for (const token of [other.token, admin.token]) {
      await invoke('readFoundPetVideo', reference, { token, error: 'PERMISSION_DENIED' })
    }
    const clipObject = object(combinedPet, reportId, 3)
    const publicUrl = 'http://' + host + ':9199/v0/b/' + bucket.name + '/o/' + encodeURIComponent(clipObject.name) + '?alt=media'
    assert.equal((await response(publicUrl)).status, 403)
    console.log('PASS interrupted upload retries, combined report and Alert deduplicate, and owner playback is private and normalized')

    const videoOnlyPet = await pet(owner.uid)
    const videoOnly = await reserve(videoOnlyPet, [], undefined, atLimit.length)
    await uploadClip(videoOnly, atLimit)
    const onlyId = (await finalize(videoOnly)).reportId
    const only = (await db.doc('foundPetReports/' + onlyId).get()).get('attachments')
    assert.deepEqual(only.map(item => item.kind), ['video'])
    assert.equal(only[0].durationMs, 30_000)

    const invalidPet = await pet(owner.uid)
    await reserve(invalidPet, [], 'INVALID_ARGUMENT', 20_000_001)
    const invalidDraft = await reserve(invalidPet, [], undefined, invalidClip.length)
    await uploadClip(invalidDraft, Buffer.alloc(20_000_001), 'INVALID_ARGUMENT')
    await uploadClip(invalidDraft, invalidClip, 'INVALID_ARGUMENT')
    const long = await reserve(invalidPet, [], undefined, tooLong.length)
    await uploadClip(long, tooLong, 'INVALID_ARGUMENT')
    console.log('PASS video-only report and malformed, oversized, and over-duration rejection')

    const inactive = await pet(owner.uid)
    const old = await reserve(inactive, [], undefined, clip.length)
    await uploadClip(old, clip)
    await inactive.ref.update({ lostMode: false })
    await inactive.publicRef.update({ lostPetMode: false })
    await finalize(old, 'FAILED_PRECONDITION')
    await cancel(old)
    await waitUntilDeleted(object(inactive, (await old.ref.get()).get('reportId'), 3))

    const expired = await pet(owner.uid)
    const pastDraft = await reserve(expired, [], undefined, clip.length)
    await uploadClip(pastDraft, clip)
    const pastTime = Timestamp.fromMillis(Date.now() - 1000)
    await pastDraft.ref.update({ expiresAt: pastTime, uploadExpiresAt: pastTime, cleanupAt: pastTime })
    await uploadClip(pastDraft, clip, 'FAILED_PRECONDITION')
    await finalize(pastDraft, 'FAILED_PRECONDITION')
    await invoke('sweepFoundPetPhotos', {}, { token: admin.token })
    await waitUntilDeleted(object(expired, (await pastDraft.ref.get()).get('reportId'), 3))

    await combinedPet.ref.delete()
    await waitUntilDeleted(clipObject)
    await invoke('readFoundPetVideo', reference, { token: owner.token, error: 'PERMISSION_DENIED' })
    console.log('PASS deactivation, expiry, abandonment and pet deletion prevent access and clean video')
  }
} finally {
  try {
    for (const { petId, publicId, ref, publicRef } of pets) {
      const reports = await db.collection('foundPetReports').where('petId', '==', petId).get()
      const alerts = await db.collection('notifications').where('petId', '==', petId).get()
      const batch = db.batch()
      for (const report of reports.docs) batch.delete(report.ref)
      for (const alert of alerts.docs) batch.delete(alert.ref)
      for (const fixture of [ref, publicRef, db.doc('publicPetLinks/' + publicId),
        db.doc('foundPetReportRateLimits/' + publicId + '_local-emulator'), db.doc('foundPetPhotoQuotas/pet' + petId)]) {
        batch.delete(fixture)
      }
      await batch.commit()
    }
    for (const ref of drafts) {
      const draft = (await ref.get()).data()
      if (!draft) continue
      for (const slot of draft.slots) {
        const file = object(draft, draft.reportId, Number(slot.id.slice(4)))
        await file.delete({ ignoreNotFound: true })
      }
      await db.doc('foundPetReportPhotoBindings/' + draft.reportId).delete()
      await ref.delete()
    }
    await Promise.all(users.map(uid => auth.deleteUser(uid)))
    console.log('CLEANUP PASS disposable fixtures removed')
  } finally {
    await deleteApp(app)
    if (videoTemp && dirname(videoTemp) === resolve(tmpdir()) && basename(videoTemp).startsWith('pawlink-video-test-')) {
      await rm(videoTemp, { recursive: true, force: true })
    }
  }
}
