# QR tag lifecycle on demo-pawlink

The private pet document ID remains the key for ownership, care history,
reminders, the Pet Diary, existing Found Pet Reports, and approved report
media. The public QR identifier is used by the public pet profile, its
private mapping, Lost Pet Mode, contact disclosure, and finder submissions.
QR export still produces the same public link format.

## Security design

- Existing active tags keep their identifiers and start at lifecycle version
  zero when the private pet has no version field. First issuance uses the
  previous owner-only, verified-account flow. A missing public ID with a
  positive version represents a revoked tag and requires the lifecycle OTP
  to issue a new one.
- Replacement and revocation delete the old public profile and its mapping
  in the same Firestore transaction that updates the private pet and writes
  the security audit event. Issuance and replacement use a 192-bit random
  public identifier. A permanent backend-only digest prevents reuse of a
  retired identifier. Retain these digests through restores and migrations.
- Lifecycle OTPs use the verified Firebase Auth email and the existing OTP
  email provider. They expire after five minutes and are bound to the account,
  pet, purpose, action, tag identifier and version, and missing-pet state.
  Each challenge allows five attempts. The request cooldown is 60 seconds
  per account for QR actions, and the hourly request and failure counters
  are shared with Lost Pet Mode. The data change consumes the code atomically.
  Initial deployment should allow outstanding OTPs to expire or ask affected
  owners to request a fresh code.
- Rotation preserves the private Lost Pet Mode flag and the owner's existing
  phone and email consent. The owner must explicitly acknowledge the warning
  for a missing pet. A confirmed change fails if Lost Pet Mode changes before
  verification. Lost Pet Mode can still be turned off when a tag is revoked.
- Public reads and submissions check the current mapping and pet state.
  Outstanding media drafts using a retired identifier cannot reserve again,
  continue uploading, or publish. Existing draft expiry and cleanup handle
  their stored bytes. Accepted reports and their approved media keep owner
  access. Revocation cannot recover information previously copied by finders.
- QR security events appear in the existing admin security logs. The audit
  records owner ID, internal pet ID, action, the versions, missing-pet state,
  and server timestamp. The new production flow stores an OTP hash and does
  not write plaintext OTP values to application logs or audit records.
- The local emulator alone writes synthetic mail to the backend-only
  demoQrTagMailbox collection. It is visible to the developer through the
  Emulator UI. It is removed on successful verification or the next request
  for the same pet. Never use production account details in the demo suite.

## Manual acceptance

For an invalid legacy tag with an intact matching mapping, select **Recover
QR Tag**, acknowledge the missing-pet warning if shown, and complete the
same OTP flow. The new tag keeps the private pet ID and related records.
For unsafe stored keys, missing mappings, or conflicting ownership, stop
and arrange a reviewed repair. Keep the private pet, its records, and
the retired-tag ledger intact. Public access keeps the standard identifier
validation throughout recovery.

1. Open Flutter Web on port 7357 with the demo-pawlink emulator configuration.
   Sign in as the synthetic owner. Open **Home → QR Code** and select a pet.
   Use a disposable synthetic pet for a full rotate and revoke exercise.
2. Download the active QR code and open its decoded link in a signed-out
   browser window. Save the old URL for comparison.
3. Select **Replace QR Tag**, read the warning, and confirm. If the synthetic
   pet is missing, verify that the dialog describes the effect on the
   physical tag. Use the latest message for that pet and action under
   **Firestore → demoQrTagMailbox** in the local Emulator UI at
   http://127.0.0.1:4000/. Enter its code before it expires. Allow at least
   60 seconds between code requests.
4. Download and print the replacement code. The old link should show the
   unavailable-tag screen. The new link should show the pet, the same Lost
   Pet Mode status, and only contact channels explicitly enabled by the
   owner. The old link should accept no finder reports.
5. Verify the pet's health history, Diary entries, reminders, and accepted
   Found Pet Reports. Check that approved evidence is still visible to the
   owner of an accepted report.
6. Select **Revoke QR Tag**, confirm, and verify with the new code. Check that
   download is disabled, the old link is unavailable, and the admin Security
   Logs show the event. Use **Generate New QR Tag** with another verified
   challenge. Compare the new link with both earlier links.
7. With a public page previously loaded, disconnect the browser. It should
   withhold contact data when the current tag status cannot be verified.
   Reconnect and confirm that a revoked URL still reports unavailable.

Run the live suite with the running demo-pawlink Emulator Suite.

    node test/security/qr-tag-lifecycle.mjs

Production verification still needs email delivery, native Android callable
and download checks, and deployment-order testing. Ship the protected
Firestore fields before enabling the lifecycle Functions. Keep retired
digests when rolling back. Restoring old public documents or mappings from
a backup can invalidate the revocation guarantee. Production media remains
disabled pending its independent staging acceptance.
