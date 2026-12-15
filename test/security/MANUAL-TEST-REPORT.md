# PawLink Found Pet Report manual test report

Environment: local `demo-pawlink` Firebase Emulator Suite. The user reported **11/11 manual checks passed** after the emulator-only submission fix. The table records the eight observations supplied for this report. The other three checks were not described individually. Screenshots, request captures, document IDs, timestamps and detailed per-check logs were not supplied, so the results below are reported observations rather than independently reproduced evidence.

| Observation | Expected result | Actual result reported |
| --- | --- | --- |
| Anonymous submission | A signed-out finder can submit a report for a pet in Lost Pet Mode in the local app. | Submission succeeded without sign-in. |
| Firestore persistence | A successful submission creates a report in Firestore. | The report persisted in Firestore. |
| Owner visibility | The pet owner can see the submitted report. | The owner saw the report. |
| Reviewed status | The owner can mark the report as reviewed. | The reviewed status updated. |
| In-app notification | Submission creates an in-app notification for the owner. | The owner received an in-app notification. |
| Cross-account isolation | A different account does not see the owner's report in the UI. | The report was isolated across accounts in the UI. |
| Rate limit | The local server rejects submissions above the per-pet limit with HTTP 429. | A submission was rejected with HTTP 429. |
| Normal Mode | A report submitted for a pet in Normal Mode is rejected with HTTP 400. | The submission was rejected with HTTP 400. |

Cross-account UI isolation covers the observed client flow. It does not establish direct Firestore or callable authorization for report review. The in-app notification observation does not establish FCM push delivery. The 429 observation does not establish the exact number of requests, elapsed window, counter rollover or production token-based limits. No manual result here establishes production App Check behavior.

## Automated baseline and rerun

The existing reports are archived byte-for-byte under [baseline-before-found-report-rerun](baseline-before-found-report-rerun/). The source and archive SHA-256 checksums matched. The Firestore and Storage report contains 69/69 passing policy cases. The Functions report contains 19/19 passing policy cases. Setup and cleanup rows are excluded from these counts.

After approval, run these sequentially from the repository root on the emulator host. The dependencies are present. The runners preflight the running `demo-pawlink` environment and use synthetic fixtures. Outputs go to their original report filenames, leaving the archived baseline available for comparison.

```powershell
npm.cmd test --prefix test/security
node test/security/functions-integration.mjs
```

The existing Functions suite covers the Lost Pet Mode and contact callable lifecycle. The rerun checks for regressions after the source change. It does not directly exercise `submitFoundPetReport` or `markFoundPetReportReviewed`.

## Production App Check source review

The callable now uses `enforceAppCheck: !isEmulator`. The emulator branch requires the Functions runtime flag, a matching `demo-pawlink` project and local service endpoints. The callable does not use request data or headers to select emulator mode. Outside this branch, App Check remains required and the rate key still combines the pet public ID and a SHA-256 hash of the App Check token. The cap of three per 30 minutes remains in the shared transaction. The emulator uses a fixed server-selected bucket for each pet. The input, Lost Pet Mode and report ownership policies were outside the change. [Functions guard](../../functions/index.js#L35) | [Callable configuration](../../functions/index.js#L991) | [Rate limiter](../../functions/index.js#L1134)

## Remaining checks and findings

- **QR creation**. Add Pet calls the backend `ensurePetQRIdentity` function. The separate QR screen's **Create Public Profile (TEST)** button still attempts direct writes to protected QR fields and collections. A missing public ID reaches a denied private pet update. An existing public ID still reaches a denied batch write. This is a source-confirmed conflict. The UI behavior has not been reproduced in this review. A follow-up should route the button through the existing owner-authorized callable or remove it if obsolete, then verify new and existing QR identities, legacy pets without a mapping, and scan-to-public-profile behavior with synthetic pets. [QR screen](../../lib/screens/qr_code_screen.dart#L22) | [Add Pet](../../lib/screens/add_pet_screen.dart#L230)
- **Found report coverage**. A follow-up local suite could verify direct owner and non-owner report access, review authorization, invalid input, and the local rate-limit boundary and window reset with synthetic fixtures. The manual flow covers the reported UI observations above.
- **Production verification**. In an authorized environment, verify that signed-out finders with valid web App Check can submit, missing or invalid attestation is rejected, and per-token rate limits work as configured. Verify real email and push delivery, secret and deployed configuration, and behavior under production load separately. The local Functions tests use simulated delivery and seeded OTP timestamps and counters.
