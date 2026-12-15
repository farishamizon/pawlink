// In-memory reference behavior for the proposed contract. No handlers or rules are deployed by this suite.
import assert from 'node:assert/strict'
import { createHash, generateKeyPairSync, verify } from 'node:crypto'
import { createRequire } from 'node:module'
import { test } from 'node:test'

const MB = 1_000_000
const minute = 60_000
const limits = { photo: 5 * MB, video: 20 * MB }
const photo = { kind: 'photo', bytes: limits.photo }
const video = { kind: 'video', bytes: limits.video }
const finderInput = { key: 'session01', lost: true, now: minute, owner: 'owner', activation: 'epoch1' }
const uploadHeaders = max => ({
  'x-goog-content-length-range': '1,' + max,
  'x-goog-if-generation-match': '0',
})

function reserve({ key, lost, deleting, now, owner, activation }, files, budget = { sessions: 2, bytes: 70 * MB }) {
  assert(lost && !deleting, 'inactive pet')
  assert(/^[a-z0-9]+$/.test(key), 'invalid server identifier')
  assert(files.filter(file => file.kind === 'photo').length <= 3, 'photo count')
  assert(files.filter(file => file.kind === 'video').length <= 1, 'video count')
  for (const { kind, bytes } of files) {
    assert(Number.isSafeInteger(bytes) && bytes > 0 && bytes <= limits[kind], 'file size or kind')
  }
  const total = files.reduce((sum, file) => sum + file.bytes, 0)
  assert(total <= 35 * MB && total <= budget.bytes && budget.sessions > 0, 'quota')
  return {
    key, owner, activation, state: 'reserved', expires: now + 15 * minute, uploadExpires: now + 5 * minute,
    files: files.map((file, index) => ({
      ...file, id: 'slot' + index, path: 'found_report_staging/' + key + '/slot' + index,
    })),
  }
}

function acceptUpload(session, slot, request) {
  assert.equal(request.path, slot.path, 'exact path')
  assert(request.now < session.uploadExpires && session.state === 'reserved', 'expired or closed')
  assert(request.bytes > 0 && request.bytes <= slot.bytes, 'size')
  assert(!slot.generation, 'create only')
  slot.generation = request.generation
}

function recordValidation(slot, generation, { contentType, durationMs }) {
  assert.equal(generation, slot.generation, 'uploaded generation')
  if (slot.kind === 'photo') assert(['image/jpeg', 'image/png', 'image/webp'].includes(contentType), 'invalid photo')
  else {
    assert.equal(contentType, 'video/mp4', 'invalid normalized video')
    assert(Number.isFinite(durationMs) && durationMs > 0 && durationMs <= 30_000, 'video duration')
  }
  slot.validatedGeneration = generation
}

function finalize(session, { lost, deleting, now, owner, activation }, fingerprint, writes) {
  if (session.state === 'committed') {
    assert.equal(fingerprint, session.fingerprint, 'changed replay')
    return session.key
  }
  assert(session.state === 'reserved' && now < session.expires, 'expired or closed')
  assert(lost && !deleting && owner === session.owner && activation === session.activation, 'pet unavailable')
  assert(session.files.every(slot => slot.generation && slot.validatedGeneration === slot.generation), 'unvalidated slot')
  session.state = 'committed'
  session.fingerprint = fingerprint
  writes.add('report:' + session.key)
  writes.add('notification:found_report_' + session.key)
  return session.key
}

function canView({ uid, currentOwner, reportOwner, deleting, attachmentId }, report) {
  return Boolean(uid && !deleting && currentOwner === uid && reportOwner === uid &&
    (report.attachments ?? []).some(item => item.id === attachmentId))
}

function cleanup(session, now) {
  const disposable = ['cancelled', 'rejected', 'deleted'].includes(session.state) ||
    (session.state === 'reserved' && now >= session.expires)
  return disposable ? session.files.filter(slot => slot.generation)
    .map(({ path, generation }) => ({ path, generation })) : []
}

const fill = (session, file = session.files[0]) => acceptUpload(session, file, {
  path: file.path, now: finderInput.now, bytes: file.bytes, generation: '42',
})

test('Normal Mode and deleting pets cannot reserve; Lost Mode can reserve within byte and count limits', () => {
  assert.throws(() => reserve({ ...finderInput, lost: false }, [photo]), /inactive pet/)
  assert.throws(() => reserve({ ...finderInput, deleting: true }, [photo]), /inactive pet/)
  assert.equal(reserve(finderInput, [photo, photo, photo, video]).files.length, 4)
  assert.throws(() => reserve(finderInput, [photo, photo, photo, photo]), /photo count/)
  assert.throws(() => reserve(finderInput, [video, video]), /video count/)
  assert.throws(() => reserve(finderInput, [{ ...photo, bytes: photo.bytes + 1 }]), /file size/)
  assert.throws(() => reserve(finderInput, [photo], { sessions: 0, bytes: 35 * MB }), /quota/)
  assert.throws(() => reserve(finderInput, [photo], { sessions: 1, bytes: 1 }), /quota/)
})

test('upload capability is confined to its path, byte allowance, expiry and first generation', () => {
  const session = reserve(finderInput, [photo])
  const slot = session.files[0]
  assert.throws(() => acceptUpload(session, slot, { path: 'another/path' }), /exact path/)
  assert.throws(() => acceptUpload(session, slot, { path: slot.path, now: session.uploadExpires }), /expired/)
  assert.throws(() => acceptUpload(session, slot, { path: slot.path, now: finderInput.now, bytes: photo.bytes + 1 }), /size/)
  fill(session)
  assert.throws(() => fill(session), /create only/)
})

test('invalid decoded type, incorrect generation, and unverifiable or excessive video duration reject', () => {
  const session = reserve(finderInput, [photo, video])
  const [image, clip] = session.files
  fill(session, image)
  fill(session, clip)
  assert.throws(() => recordValidation(image, '42', { contentType: 'image/svg+xml' }), /invalid photo/)
  assert.throws(() => recordValidation(image, '43', { contentType: 'image/jpeg' }), /generation/)
  for (const durationMs of [undefined, NaN, 0, 30_001]) {
    assert.throws(() => recordValidation(clip, '42', { contentType: 'video/mp4', durationMs }), /duration/)
  }
  recordValidation(clip, '42', { contentType: 'video/mp4', durationMs: 30_000 })
})

test('lost-mode deactivation, pet deletion, owner change and session expiry block finalization', () => {
  const session = reserve(finderInput, [photo])
  fill(session)
  const writes = new Set()
  assert.throws(() => finalize(session, finderInput, 'same', writes), /unvalidated/)
  recordValidation(session.files[0], '42', { contentType: 'image/jpeg' })
  for (const change of [{ lost: false }, { deleting: true }, { owner: 'other' }, { activation: 'epoch2' }]) {
    assert.throws(() => finalize(session, { ...finderInput, ...change }, 'same', writes), /pet unavailable/)
  }
  assert.throws(() => finalize(session, { ...finderInput, now: session.expires }, 'same', writes), /expired/)
  assert.equal(writes.size, 0)
})

test('a retry returns the same report and notification; a changed replay rejects', () => {
  const session = reserve(finderInput, [photo])
  fill(session)
  recordValidation(session.files[0], '42', { contentType: 'image/jpeg' })
  const writes = new Set()
  assert.equal(finalize(session, finderInput, 'same', writes), session.key)
  assert.equal(finalize(session, finderInput, 'same', writes), session.key)
  assert.deepEqual([...writes], ['report:session01', 'notification:found_report_session01'])
  assert.throws(() => finalize(session, finderInput, 'different', writes), /changed replay/)
  assert.deepEqual(cleanup(session, session.expires), [])
})

test('media access requires the current owner, correct report attachment and a live pet; legacy text remains readable', () => {
  const request = { uid: 'owner', currentOwner: 'owner', reportOwner: 'owner', attachmentId: 'slot0' }
  const report = { attachments: [{ id: 'slot0' }] }
  assert(canView(request, report))
  for (const change of [{ uid: undefined }, { uid: 'other' }, { currentOwner: 'other' }, { deleting: true }, { attachmentId: 'wrong' }]) {
    assert.equal(canView({ ...request, ...change }, report), false)
  }
  const textOnly = { message: 'Sighting', status: 'pending' }
  assert.deepEqual(textOnly.attachments ?? [], [])
  assert.equal(textOnly.message, 'Sighting')
  assert.equal(canView(request, textOnly), false)
})

test('expired, failed validation, cancelled and deleted uploads are swept by exact generation', () => {
  const session = reserve(finderInput, [photo])
  fill(session)
  assert.deepEqual(cleanup(session, session.expires - 1), [])
  const target = [{ path: session.files[0].path, generation: '42' }]
  assert.deepEqual(cleanup(session, session.expires), target)
  for (const state of ['rejected', 'cancelled', 'deleted']) {
    assert.deepEqual(cleanup({ ...session, state }, finderInput.now), target)
  }
})

test('local V4 signing binds PUT, exact path, five-minute expiry and both guard headers', async () => {
  const require = createRequire(new URL('../../functions/index.js', import.meta.url))
  const { Storage } = require('@google-cloud/storage')
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 })
  const storage = new Storage({
    projectId: 'demo-pawlink',
    credentials: {
      client_email: 'signer@demo-pawlink.iam.gserviceaccount.com',
      private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
    },
  })
  const now = new Date(Math.floor(Date.now() / 1000) * 1000)
  const exactPath = 'found_report_staging/session01/slot0'
  const guards = uploadHeaders(limits.photo)
  const [signed] = await storage.bucket('demo-pawlink.appspot.com').file(exactPath).getSignedUrl({
    version: 'v4', action: 'write', accessibleAt: now, expires: now.getTime() + 5 * minute,
    extensionHeaders: guards,
  })
  const url = new URL(signed)
  assert.equal(url.pathname, '/demo-pawlink.appspot.com/' + exactPath)
  assert.equal(url.searchParams.get('X-Goog-Expires'), '300')
  const signature = Buffer.from(url.searchParams.get('X-Goog-Signature'), 'hex')
  url.searchParams.delete('X-Goog-Signature')
  const signedHeaders = 'host;x-goog-content-length-range;x-goog-if-generation-match'
  assert.equal(url.searchParams.get('X-Goog-SignedHeaders'), signedHeaders)
  const canonicalQuery = [...url.searchParams].sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
    .map(([key, value]) => encodeURIComponent(key) + '=' + encodeURIComponent(value)).join('&')
  const date = url.searchParams.get('X-Goog-Date')
  const scope = url.searchParams.get('X-Goog-Credential').split('/').slice(1).join('/')
  const signedRequest = (method, pathname, headers, query = canonicalQuery) => {
    const values = { host: url.host, ...headers }
    const canonicalHeaders = signedHeaders.split(';').map(name => name + ':' + (values[name] ?? '') + '\n').join('')
    const digest = createHash('sha256').update([method, pathname, query, canonicalHeaders, signedHeaders, 'UNSIGNED-PAYLOAD'].join('\n')).digest('hex')
    return verify('RSA-SHA256', Buffer.from(['GOOG4-RSA-SHA256', date, scope, digest].join('\n')), publicKey, signature)
  }
  assert(signedRequest('PUT', url.pathname, guards))
  assert.equal(signedRequest('GET', url.pathname, guards), false)
  assert.equal(signedRequest('PUT', url.pathname + 'other', guards), false)
  assert.equal(signedRequest('PUT', url.pathname, uploadHeaders(limits.video)), false)
  assert.equal(signedRequest('PUT', url.pathname, { ...guards, 'x-goog-if-generation-match': '1' }), false)
  assert.equal(signedRequest('PUT', url.pathname, guards, canonicalQuery.replace('Expires=300', 'Expires=600')), false)
})
