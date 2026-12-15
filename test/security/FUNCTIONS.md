# PawLink Cloud Functions integration tests

Execution is pending approval. From the repository root on the emulator host, after approval, run:

```powershell
node test/security/functions-integration.mjs
```

This uses the installed Firebase client test dependencies in `test/security` and Firebase Admin dependency in `functions`. Keep the current emulator processes running. No dependency changes are needed for the existing setup.

## Scope and isolation

- Preflight matches the running hub on `127.0.0.1:4400` to the temporary `demo-pawlink` locator, checks all four service endpoints, rejects conflicting environment settings, and requires the known dummy local secret. The runner uses only the local Auth, Firestore and Functions endpoints. Callable requests use the `demo-pawlink/asia-southeast1` path and reject redirects.
- Setup creates two unique verified Auth emulator accounts and an isolated pet, mapping, public profile and contact profile. Callable requests use emulator-issued ID tokens or an anonymous context. Privileged SDK contexts are used for fixture setup, audit observations and targeted cleanup. Authorization outcomes come from the callable responses.
- Cleanup removes only generated accounts and fixture paths. Generated audit and notification IDs are found by querying for the synthetic owner UID. The existing rules runner and `security-report.json` are untouched. This runner writes `test/security/functions-report.json`.
- Each test has an ID, expected and actual result, and PASS, FAIL or SKIP status. The scenario stops after the first failure to avoid running assertions on an invalid fixture state. Later cases are marked SKIP. Cleanup runs on ordinary failures. A process interruption or uncertain timeout can leave synthetic state.

## Test plan

| Test ID | Expected policy |
| --- | --- |
| CF-01 | Anonymous contact lookup in Normal Mode withholds phone and email even with phone consent |
| CF-02, CF-03, CF-19 | Non-owner OTP request and verification, and anonymous deactivation are denied |
| CF-04, CF-05 | A valid owner request succeeds, and an immediate second request hits the cooldown |
| CF-06 | An account already at the request cap is denied with no active pet cooldown |
| CF-07 | An expired challenge is rejected |
| CF-08, CF-18 | Account-wide failure cap and the per-challenge attempt cap each block verification |
| CF-09, CF-10 | Two concurrent legitimate submissions yield one activation, both mode flags active, one audit and linked notification, and a consumed challenge |
| CF-11, CF-12 | Phone-only and email-only consent disclose only the enabled contact channel |
| CF-13, CF-14 | Non-owner deactivation is denied and owner deactivation succeeds |
| CF-15, CF-16 | Deactivation revokes contact disclosure, and a consumed challenge cannot reactivate the pet |
| CF-17 | The lifecycle yields one activation audit and one deactivation audit, linked notifications and two inactive mode flags |

## Limits

Email delivery is simulated. The request control verifies the callable response. Verification uses explicitly seeded synthetic challenge state and the emulator-only dummy key. The suite does not read OTP logs or submit any codes issued to existing accounts. Resend delivery, inbox receipt, delivery failure recovery and production secret handling remain unverified.

Rate and expiration boundaries are exercised with seeded timestamps and counters. Elapsed cooldown and window rollover, failure-counter accumulation over time, and production concurrency under load require additional verification. Two concurrent requests verify the observable result in this emulator session, with scheduling controlled by the runtime.

The local callable protocol and Auth emulator do not establish production App Check enforcement, real credential behavior, deployed access settings, FCM delivery, or production infrastructure rate limiting. The suite does not contact those services.
