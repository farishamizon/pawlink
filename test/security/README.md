# PawLink backend security regression tests

Approval is pending. These commands are for use after approval, from the repository root on the Windows emulator host. Use Node.js 20 or later. Dependency installation contacts the npm registry.

```powershell
npm install --prefix test/security --ignore-scripts --no-audit --no-fund
npm test --prefix test/security
```

The runner uses the official Firebase Rules Unit Testing library and the rules already loaded by the running emulators. It does not upload or reload rules. Use this suite with the PawLink demo session whose hub is on port 4400 and whose project-specific locator is in the Node temporary directory. Preflight verifies that the live hub matches that locator and advertises the four expected loopback services before initializing the Firebase SDK. Conflicting project, emulator, credential, or proxy settings cause the run to stop. The SDK uses Firestore at port 8080 and Storage at port 9199 with the demo bucket. The runner makes no Auth or Functions calls. [Firebase Rules Unit Testing API](https://firebase.google.com/docs/reference/emulator-suite/rules-unit-testing/rules-unit-testing)

All fixture IDs and mock UIDs are generated per run. The setup and cleanup context is privileged only for these named fixtures. Every access-control assertion uses an authenticated or anonymous client context. Pet updates use fields outside the public sync trigger's watched fields. Cleanup deletes only the recorded fixture paths and photo, including paths where an unexpected allow could create a record. If the run is interrupted, the report or console may be incomplete and synthetic fixtures may remain. The runner does not use any project-wide clearing API.

## Report

The console table and `test/security/security-report.json` record each attempted check's test ID, expected result, observed result, status, and classification. A negative assertion passes only when the SDK returns a permission-denied error recognized by `assertFails`. An unexpected allow on a synthetic fixture is reported separately from setup, transport, malformed request, and positive-control failures. A setup failure aborts the policy checks. Storage checks that depend on a failed baseline are marked SKIP. Any failure produces a nonzero exit code. Confirm emulator rule provenance before treating an unexpected allow as a repository vulnerability.

| Test IDs | Policy covered |
| --- | --- |
| FS-01 to FS-05 | Owner profile read and update, cross-account restrictions, and anonymous denial |
| FS-06 to FS-19 | Owner pet read, create and update, cross-account restrictions, and backend-owned fields including Lost Pet Mode |
| FS-20 to FS-23 | Owner-only medical note read and update |
| FS-24 to FS-27 | Backend-only pet delete and owner-scoped pet queries |
| PUB-01 to PUB-06 | Anonymous get by public ID, denied collection queries, and backend-only writes |
| Collection/get, /create, /update, /delete | Private public-ID mapping, OTP challenges and counters, audit logs, found-report counters, and device tokens |
| ST-01 to ST-12 | Owner-only photo writes, public object access, MIME allowlist, exclusive 5 MiB limit, overwrite and delete protection |

## Static review

- **Request authorization and delivery**. The request handler requires authentication and a verified, enabled Firebase Auth account with an email. It checks pet ownership, deletion state, Normal Mode, the public mapping and profile before reserving a challenge in a transaction. It uses the account email. The emulator simulates email delivery and logs the test code. The delivery update checks the request ID to avoid marking a superseded challenge as sent.
- **Verification, expiration and single use**. The verification handler rechecks ownership and mapping. It requires a sent challenge bound to the UID and pet and compares the submitted code with a keyed hash. Challenges expire after five minutes. Successful verification updates private and public Lost Pet Mode and consumes the challenge in the same transaction as the audit write.
- **Rate limiting**. Requests have a 60-second per-pet cooldown for the requesting UID. The user window allows up to five requests and blocks at ten counted verification failures per hour. Each challenge permits at most five counted failures. Incorrect hashes increment both counters transactionally. Validation and unavailable, expired or already consumed challenges can return before failure counters are incremented.
- **Contact disclosure**. The normal-mode path of `getLostPetContact` returns `available: false` before reading the owner's profile. Disclosure requires both public and private Lost Pet Mode flags to be true, a matching mapping, a pet outside deletion, and the relevant owner opt-in.
- **Flutter integration**. The Lost Pet Mode and OTP screens use callable Functions. The public web screen reads a by-ID Firestore document and uses the contact callable. The separate QR screen still contains direct writes to `pets.publicId`, `publicPetLinks`, and `publicPets`. Its new-QR path conflicts with the rules as written. This is a source-level integration finding. [Functions source](../../functions/index.js) | [QR screen](../../lib/screens/qr_code_screen.dart)

## Separate verification

Rules testing mock identities cover rule evaluation. Callable identity, expiry timing, replay and concurrent code submission, email delivery, and delivery failure handling require separate integration verification. The contact callable was reviewed statically. The anonymous public document check uses an intentionally limited fixture, so it cannot establish the contents of other public documents or validate all backend publication paths. Firestore returns full public documents and relies on backend writers to omit private fields. Storage checks size and declared MIME metadata, independent of image-byte validation. If Storage cannot evaluate its Firestore ownership lookup in the running emulator, the owner-upload control fails and dependent cases are skipped. Emulator results apply to the loaded rule state. Production was outside this review.
