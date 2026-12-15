# Authentication, onboarding and navigation

## Startup state machine
```mermaid
flowchart TD
 A[Launch or deep link] --> B[Load secure session and pending route]
 B --> C{Valid session?}
 C -->|Yes| D{Onboarding complete?}
 C -->|No| E[Welcome or public page]
 E --> F[Phone and country code]
 F --> G[WhatsApp OTP]
 G --> H[Verify and restore or create account]
 H --> D
 D -->|No| I[Required profile and terms]
 I --> J[Optional cricket setup]
 D -->|Yes| K[Resolve pending route]
 J --> K
 K --> L[Home or original destination]
```
Do not fetch entire database before auth. Public links render without login. Existing session refresh silently; offline cached home for previously authenticated users, but no new protected operations without applicable authorisation. Expired/revoked session returns to login while retaining safe pending destination. Logout clears private cache and credentials; warn before abandoning unsynced scoring.

## Screens and acceptance
| Screen | Content and behaviour | Completion |
|---|---|---|
| Splash | Logo, short session restore; retry/offline if needed | No indefinite spinner |
| Welcome | Continue with WhatsApp, browse as guest, terms/privacy links | Returning users skip marketing |
| Phone | Country picker default India +91, E.164 validation, consent notice | Request only after valid input |
| OTP | Six digits, paste, masked phone, change number, resend countdown | Server verifies; no notification-reading permission |
| Profile | Full name, suggested unique username, required terms version | Save and resume across restart |
| Cricket setup | Optional role, batting/bowling style, city, photo, interests | Skip allowed; not permission assignment |
| Existing player | Privacy-safe claim candidates or create profile | Conflicts reviewed; skip allowed |
| Personalise | Follow teams/players, choose notification preferences | Optional; no forced contacts/location |
| Finish | Contextual next action or original invitation | No forced tour |
| Settings | Profile, privacy, devices, change number, recovery, deletion | Server-backed |

Required onboarding is only verified phone, name, username and terms acceptance. Optional screens must not block tournament registration. No permanent role selector. Prompt notification permission only when enabling reminders; photo permission only when selecting photo. Age/guardian requirements and public visibility policy must be decided before launch; collect minimal data.

## Authentication contracts
OTP challenge: purpose, phone, challenge ID, digest, expiry, attempt count, consumed/superseded timestamps. Six digits CSPRNG, HMAC keyed by server secret and challenge ID, constant-time compare. Five minutes, 60s resend, five attempts, per-number/IP/device limits and abuse controls. Atomic verification, no account creation until success. Return generic responses to avoid enumeration. Provider outage returns retryable unavailable state; never bypass OTP. Access token 15m, rotating refresh 30d proposed; reuse detection, revoke session family, secure Flutter storage, web HttpOnly secure cookie and CSRF. Existing email/password users link phone after legacy authentication; never merge by name or unverified number. Number change requires recent auth and new number verification, old number when possible; recovery reviewed with audit. Admin MFA independent of WhatsApp.

## Deep links
Android verified App Links for existing domain with correct package `com.actiscore.acticos` and release signing fingerprints. Web fallback supports full registration, not just install CTA. Allowlisted internal route + scoped invite token stored before login; validate expiry and access after onboarding. No open redirects. Public tournament share metadata, canonical stable ID, no private information. If app not installed, web works; do not promise deferred install attribution without implementation. Test cold/warm start, logged in/out, expired invite, cancelled OTP, process kill, registration closed during login and return to original destination.

## First-use journeys
Player: claim/create identity → profile → join team via invite → view stats. Captain: create team → invite players → register squad. Organiser: create draft → publish → share link → approve registrations → publish fixtures → assign officials → finalise results. Scorer: accept assignment → download match → toss → score → sync → finalise. Broadcaster: accept permission → choose theme → copy output link → optional bridge pairing. Spectator: open public scorecard → optionally follow after login. All use same account.
