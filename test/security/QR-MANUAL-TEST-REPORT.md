# PawLink manual QR functional test report

All five checks passed according to the manual results reported for the local `demo-pawlink` Firebase Emulator Suite. The procedures below describe how to repeat each check. The observed results record the supplied evidence.

| Test | Objective | Procedure | Expected result | Observed result | Status |
| --- | --- | --- | --- | --- | --- |
| QR-01 | Verify automatic QR creation when adding a pet. | As the owner, add a synthetic pet with a complete profile. Open its QR screen. | The QR code appears without a separate generation action. | Automatic QR generation for the newly created pet passed. | PASS |
| QR-02 | Verify anonymous public access and owner privacy. | Open the public QR link in a signed-out browser session and inspect the displayed profile. | The public profile loads and private owner information is withheld. | Anonymous access worked and private owner information was withheld. | PASS |
| QR-03 | Verify QR generation for a legacy pet and persistence of its public ID. | Open a synthetic legacy pet without a public ID, select **Generate QR code**, and reopen the screen to check the saved identity. | Generation succeeds and the same public ID is available after reopening. | Legacy generation and public ID persistence passed. | PASS |
| QR-04 | Verify an existing identity is preserved without duplicating public records. | Record the existing public ID and corresponding mapping and profile. Revisit the QR screen and compare the records. | The public ID is preserved and no duplicate mappings or profiles are created. | The existing identity was preserved without duplicate public mappings or profiles. | PASS |
| QR-05 | Verify that incomplete profiles cannot be assigned a public identity. | Open **Incomplete Test Cat**, which has no `breed` or `publicId` field, and select **Generate QR code**. Inspect the pet and public collections after the rejection. | Generation is rejected and leaves the private pet and public identity records unchanged. | The app displayed “Please complete the pet profile first. [400]”. Firestore inspection confirmed `publicId` was still absent and `lostMode` was still `false`. `publicPetLinks` and `publicPets` each retained their original three documents. | PASS |

## Limitations

These are user-reported manual results. The supplied notes do not include screenshots, request traces, or individual record IDs and before/after snapshots for tests 1 through 4. For Test 5, the reported collection counts document the observed counts on this run. No automated coverage is claimed for these five manual scenarios. Production behavior was outside the test scope.

## Follow-up UI finding

The QR screen now derives Share, Save, and Preview availability from the same pet stream used to render the QR. Share and Save remain placeholders.

## Manual emulator regression evidence

| Test | Status | Observed result |
| --- | --- | --- |
| QR-REG-01 | PASS | Luna retained its existing QR identity. All three actions enabled, Preview worked, and Share and Save showed their placeholder messages. |
| QR-REG-02 | PASS | Incomplete Test Cat kept all three actions disabled before and after rejection. The expected validation error appeared and Generate remained available for retry. |
| QR-REG-03 | PARTIAL PASS | One generation POST returned HTTP 200 in 205 ms. The QR rendered and the action buttons enabled. Pending-state behavior and duplicate interaction were not verified during the manual run. |
| QR-REG-04 | PASS | The user verified the invalid-ID message, disabled actions, and zero generation requests. A follow-up read-only query against local demo-pawlink confirmed the full stored publicId matched the seeded value: invalid-47ac38ce92bc471ea8dfb3696416e948. |

## Automated widget evidence

Both widget tests passed. The suite in [qr_code_screen_test.dart](../qr_code_screen_test.dart) uses in-memory pet updates and a controlled generation future. It covers QR-REG-03 pending-state controls, duplicate request prevention, enabling the actions when a valid ID arrives, and error handling with retry. It exercises the Flutter screen without Firebase or emulator access. Actual callable behavior and persistence are covered only by the applicable manual emulator observations above.
