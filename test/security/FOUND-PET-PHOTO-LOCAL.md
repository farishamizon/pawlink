# Found Pet Report photos on demo-pawlink

## User-confirmed browser results

The user confirmed that the signed-out finder could select photos, that the
three-photo limit held, that image previews displayed, and that report
submission succeeded. The owner could retrieve the report and view its photos.

The photo endpoints register only when the Functions runtime passes PawLink's
isolated emulator checks. The Flutter photo controls appear only in a build
with `USE_FIREBASE_EMULATORS=true`. The production text-only callable stays
available. Storage rules continue to deny client object access at the new
photo paths.

## Demonstration

1. Use the isolated Firebase launcher from the repository README and run
   `node scripts/seed-local-firebase.cjs`.
2. Start Flutter Web with
   `flutter run -d web-server --web-hostname 127.0.0.1 --web-port 7357 --dart-define=USE_FIREBASE_EMULATORS=true`.
3. Open `http://127.0.0.1:7357/pet/postscreeningpubliclost` in a signed-out
   browser. Choose **I Found This Pet**. Add a location and pick or capture
   one to three JPEG, PNG, or WebP photos, each no larger than **5,000,000
   bytes**. Preview and remove a selection before submitting. Submit a report
   and observe the per-photo progress. The normal fixture at
   `/pet/postscreeningpublicnormal` has no finder report action.
4. Sign in to the same local app as `owner@pawlink.example.test` with
   `PawLink-demo-only-7357`. Open **Found Pet Reports**, view each photo, and
   mark the report reviewed. Check the associated in-app Alert. The
   emulator simulates FCM.

Run the live photo, text, OTP/contact and rules regressions with the existing
emulator suite:

```powershell
node test/security/found-pet-photo-flow.mjs
node test/security/found-pet-text-flow.mjs
node test/security/functions-integration.mjs
node test/security/diary-photo-rules.mjs
npm.cmd test --prefix test/security
```

## Local implementation and staging gates

- The finder creates a cryptographically random draft capability. The backend
  stores its SHA-256 digest as the session ID, derives every photo path, and
  binds the immutable report contents and expected byte count for each slot.
  The upload grant lasts five minutes and the draft lasts 15. Limits include
  two active reservations per pet, three in 30 minutes, and a 100 MB daily
  demo cap. Publication also shares the existing text report rate limit.
- The emulator transport sends one Base64 image per callable request.
  Invalid input is discarded in memory; raw photos are never persisted.
  The server uses Sharp 0.35.6 and libvips, allows only JPEG, PNG and WebP
  loaders, caps source images at 24 megapixels and 8,000 pixels per side,
  rejects animated images, and re-encodes a JPEG no larger than 1,600 pixels
  on either side without EXIF or GPS. Native decoder work has a timeout and
  bounded concurrency. The private object is created once, using a generation
  precondition, and its generation is stored in a server-only binding.
- The local draft binds the Firestore pet version as a conservative Lost Mode
  activation check. Any private pet edit, including deactivation followed by
  reactivation, invalidates an open draft. Staging should use a dedicated
  server-owned activation epoch so unrelated edits need not invalidate uploads.
- The committed report contains attachment display metadata only. The owner
  callable verifies report and current pet ownership before and after byte
  retrieval. It returns bytes, with no URL or persistent download token.
  Report publication and the existing deterministic Alert share one Firestore
  transaction. Existing photo-free reports render as before.
- Cancellation and rejection delete exact generations. Deletion triggers cover
  report and pet removal, and a Storage finalize trigger catches late orphaned
  writes. Startup traffic does not act as a timer: a new reservation sweeps
  expired drafts, and a signed-in local administrator can call
  `sweepFoundPetPhotos` to sweep during idle testing. A periodic durable sweep
  and retention policy are required before staging approval.
- Before enabling any non-emulator flow, verify actual signed PUT size,
  exact-path, expiry, create-only and CORS enforcement in an isolated staging
  environment. Review keyless signing IAM, real App Check, abuse counters,
  queued worker isolation, hard ingress limits, object lifecycle and billing,
  and iPhone Safari and Android Chrome camera/gallery behavior. The local
  callable does not implement the staging signed upload transport.
