# ActiScore V2 — Implementation plan

Status: proposed; all tasks unchecked until repository evidence and tests exist. Work in dependency order, small reviewable commits, preserve existing work. No calendar estimate before audit.

| Phase | Deliverables | Exit gate |
|---|---|---|
| 0 Audit | Inventory routes/schema/screens, git status, tests, baseline screenshots, migration/backup plan, issue register | Existing tests recorded; unresolved decisions raised; no overwritten work |
| 1 Foundation | API v1, migrations, resource policies, secret rotation, session model, safe public projections | Cross-account access tests pass; no new global keys |
| 2 WhatsApp + auth | Baileys adapter, Meta adapter/mock, encrypted state, queue, admin accounts/routing/templates, OTP/session APIs | Dev QR and OTP end-to-end; restart and abuse tests; live Meta explicitly pending if no credentials |
| 3 Onboarding | Flutter startup, welcome/phone/OTP/profile/optional setup, web auth, App Links, pending route, legacy linking | New/returning users, process restart and deep-link journeys pass |
| 4 Teams | Ownership, membership, invitations, player claims, team roster | Captain creates team, invited player joins, history preserved |
| 5 Tournaments | Wizard, public share page, registration, roster review, capacity, organiser workspace | WhatsApp link → OTP → team submission → approval works on app and web; capacity race passes |
| 6 Fixtures | Stages, scheduling, publish, dependencies, standings rules | Round robin/byes/knockout/group tests, no conflicting fixtures |
| 7 Scoring | Canonical reducer, commands, lease, SQLite outbox, corrections, committed SSE | Golden parity, offline recovery, concurrent scorer and result tests |
| 8 Stats/officials | Assignments, MVP/badges, career, outbox notifications | Final result propagates exactly once internally; correction recomputes |
| 9 Broadcast | Theme editor/package validation, stable URL, scoped device pairing, replay driver integration | OBS graphics, replay restore and disconnected bridge tests; no fake video |
| 10 Community/store/watch | Server persistence, follow-only discovery, moderation, entitlements, configured streams | Cross-device consistency; privacy; demo checkout clearly labelled |
| 11 Release | Security, load, accessibility, migration rehearsal, backup restore, CI, monitoring, production Meta setup | All launch blockers closed; owner signs off on costs, policy and live provider tests |

## Execution rules
- [ ] Audit actual code and update baseline report before changing architecture.
- [ ] Write failing regression tests for each bug; implement backend, migrations, UI and tests as vertical slices.
- [ ] Keep legacy compatibility only where safe; feature flags and staged rollout.
- [ ] Use actual backend data; no fake success, placeholder actions or production mock OTP.
- [ ] Update SYSTEM_DESIGN.md as-built status, OpenAPI, migration notes and test evidence after each phase.
- [ ] Record changed files, commands run, results, known blockers and next task in PROGRESS.md.

## Release acceptance journeys
1. New user receives Baileys OTP in dev, verifies, creates profile, restarts and stays logged in; wrong/expired/resend and abuse limits work.
2. Existing user links verified phone without losing matches, stats or teams.
3. Organiser publishes tournament, shares via native WhatsApp; captain opens link without app, logs in on web, creates/selects team, submits squad; organiser approves; duplicate/capacity conflicts rejected.
4. Fixtures publish, scorer accepts, scores offline, restarts, reconnects, resolves conflicts; public scorecard and overlay reflect committed events only.
5. Match finalises; standings, awards and stats update; correction audited and recomputed.
6. Broadcaster uses stable link; theme switches without URL change; replay uses local driver and restores live on failure.
7. Admin connects official provider, maps approved templates, tests and switches routing without app update; queued jobs remain pinned; live Meta testing required for production.
8. Follow/unfollow persists across devices; blocked/private profiles excluded; account deletion and consent settings respected.

## Launch blockers
Shared sync/admin secrets, unrestricted resource mutations, legacy snapshot overwrite, missing ownership, public PII, unverified production OTP provider, unreliable queue/host, untrusted package execution, missing backup restore, unresolved migration conflicts. Payments and hosted video are optional separate releases; do not imply completed functionality.

## Owner decisions
Confirm fee/payment scope, supported competition formats and rules, privacy/age/retention policy, production hosting budget, Meta credentials/templates, any destructive migration. Proceed with reversible defaults elsewhere; ask only when material ambiguity blocks safe implementation.
