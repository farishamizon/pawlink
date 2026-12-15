import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { setTimeout } from 'node:timers/promises'
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing'
import { doc, setDoc, updateDoc, deleteDoc, writeBatch } from 'firebase/firestore'
import { deleteObject, getBytes, getMetadata, ref, uploadBytes } from 'firebase/storage'

const projectId = 'demo-pawlink'
const host = '127.0.0.1'
const ports = { auth: 9099, firestore: 8080, functions: 5001, storage: 9199 }
const bucket = 'gs://demo-pawlink.appspot.com'
const petId = 'diarytest' + randomUUID().replaceAll('-', '')
const ownerId = petId + 'owner'
const entryId = 'entry'
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jv2sAAAAASUVORK5CYII=', 'base64')
const makePath = (label) => 'diary_photos/' + petId + '/' + entryId + '/' + label.repeat(20) + '.png'
const photo = makePath('a')
const second = makePath('b')
const third = makePath('c')
const unreserved = makePath('d')
const orphan = 'diary_photos/' + petId + '/missing/' + 'e'.repeat(20) + '.png'
const profile = 'pet_photos/' + petId + '/profile.jpg'
const image = { contentType: 'image/png' }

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
const rules = await readFile(new URL('../../storage.rules', import.meta.url), 'utf8')
const env = await initializeTestEnvironment({
  projectId,
  firestore: { host, port: ports.firestore },
  storage: { host, port: ports.storage, rules },
})
try {
  const owner = env.authenticatedContext(ownerId)
  const other = env.authenticatedContext(petId + 'other')
  const anon = env.unauthenticatedContext()
  const db = owner.firestore()
  const pet = doc(db, 'pets', petId)
  const entry = doc(db, 'pets', petId, 'medicalNotes', entryId)
  const ownerFiles = owner.storage(bucket)
  const otherFiles = other.storage(bucket)
  const anonFiles = anon.storage(bucket)
  await assertSucceeds(setDoc(pet, { ownerId, name: 'Synthetic diary pet', lostMode: false }))
  await assertSucceeds(setDoc(entry, {
    entryKind: 'diary', photoPaths: [], pendingPhotoPaths: [photo, second, third],
  }))
  await assertFails(uploadBytes(ref(otherFiles, photo), png, image))
  await assertFails(uploadBytes(ref(anonFiles, photo), png, image))
  await assertFails(uploadBytes(ref(ownerFiles, unreserved), png, image))
  await assertSucceeds(uploadBytes(ref(ownerFiles, photo), png, image))
  await assertSucceeds(uploadBytes(ref(ownerFiles, photo), png, image))
  await assertFails(getMetadata(ref(ownerFiles, photo)))
  console.log('DIARY-01 PASS: owner may upload/retry a reserved object; others and unreserved paths denied')

  await assertFails(uploadBytes(ref(ownerFiles, second), new Uint8Array(5 * 1024 * 1024), image))
  await assertFails(uploadBytes(ref(ownerFiles, second), new Uint8Array(0), image))
  await assertFails(uploadBytes(ref(ownerFiles, second), png, { contentType: 'text/plain' }))
  await assertFails(uploadBytes(ref(ownerFiles, second), png, { contentType: 'image/jpeg' }))
  await assertSucceeds(uploadBytes(ref(ownerFiles, second), png, image))
  console.log('DIARY-02 PASS: exact size boundary, empty files, invalid and mismatched MIME types denied')

  await assertSucceeds(updateDoc(entry, { photoPaths: [photo, second], pendingPhotoPaths: [] }))
  const data = await assertSucceeds(getBytes(ref(ownerFiles, photo)))
  assert.deepEqual(Buffer.from(data), png)
  for (const files of [otherFiles, anonFiles]) {
    await assertFails(getBytes(ref(files, photo)))
    await assertFails(deleteObject(ref(files, photo)))
  }
  await assertFails(uploadBytes(ref(ownerFiles, photo), png, image))
  console.log('DIARY-03 PASS: owner authenticated byte readback; non-owner/anonymous denial; published object protected from overwrite')

  await assertSucceeds(updateDoc(entry, {
    photoPaths: [second], pendingPhotoDeletes: [photo],
  }))
  await assertFails(getBytes(ref(ownerFiles, photo)))
  await assertSucceeds(deleteObject(ref(ownerFiles, photo)))
  await assertSucceeds(updateDoc(entry, { photoDeleting: true, pendingPhotoPaths: [third] }))
  await assertFails(getBytes(ref(ownerFiles, second)))
  await assertFails(uploadBytes(ref(ownerFiles, third), png, image))
  await assertSucceeds(deleteObject(ref(ownerFiles, second)))
  await assertSucceeds(deleteDoc(entry))
  console.log('DIARY-04 PASS: photo removal and entry deletion revoke reads and permit owner cleanup; deletion blocks new uploads')

  await assertSucceeds(uploadBytes(ref(ownerFiles, profile), png, image))
  await assertSucceeds(getMetadata(ref(anonFiles, profile)))
  await assertFails(deleteObject(ref(otherFiles, profile)))
  console.log('DIARY-05 PASS: public profile photo remains anonymously readable and owner-managed')

  // Simulate a late object finalization after the diary entry is gone.
  await env.withSecurityRulesDisabled(async (ctx) => {
    const object = ref(ctx.storage(bucket), orphan)
    await uploadBytes(object, png, image)
    for (let attempt = 0; attempt < 30; attempt++) {
      try {
        await getMetadata(object)
      } catch (error) {
        if (error.code === 'storage/object-not-found') return
        throw error
      }
      await setTimeout(500)
    }
    throw new Error('Late orphan was not removed by cleanupAbandonedDiaryPhoto')
  })
  console.log('DIARY-06 PASS: Functions emulator removes an orphan finalized after entry deletion')
} finally {
  try {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const files = ctx.storage(bucket)
      for (const path of [photo, second, third, unreserved, orphan, profile]) {
        try {
          await deleteObject(ref(files, path))
        } catch (error) {
          if (error.code !== 'storage/object-not-found') throw error
        }
      }
      const db = ctx.firestore()
      const batch = writeBatch(db)
      batch.delete(doc(db, 'pets', petId, 'medicalNotes', entryId))
      batch.delete(doc(db, 'pets', petId))
      await batch.commit()
    })
    console.log('CLEANUP PASS')
  } finally {
    await env.cleanup()
  }
}
