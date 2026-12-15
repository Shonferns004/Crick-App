# Proposed relational model and API contracts

Audit existing schema first; names below are logical targets, not instructions to duplicate existing tables. UUID or existing stable IDs, timestamptz UTC, explicit FKs, indexes on FK and pagination fields, checks and unique constraints. Keep historical IDs. Use transactions for invariants; no direct client writes to protected tables.

| Domain | Entities and constraints |
|---|---|
| Identity | users(unique verified phone_e164, username, onboarding_completed_at), player_profiles, player_claims, user_consents(version), auth_sessions(refresh hash, family, expiry), user_devices, otp_challenges, recovery_requests |
| Teams | teams(owner_user_id), team_memberships(team_id, player_id, role, state, effective dates), team_invitations(token hash, expiry), team_staff(user_id, role); unique active membership |
| Tournament | tournaments(owner, state, registration_state, capacity, rules_version), tournament_staff, registrations(tournament_id, team_id, status, fee_status), registration_roster(player_id), stages, groups, group_memberships, fixtures(stage, slot, match_id, schedule, dependency), rules_versions, standings_projection; unique active registration and fixture-match mapping |
| Match | matches(tournament_id nullable, fixture_id nullable, revision, state, rules_version), match_players(snapshot), innings, ball_events(sequence, command_id, payload, correction_ref), scorer_leases(epoch, expiry), result_revisions, match_officials; unique match sequence and command id |
| Stats | player_match_stats, career_stats, mvp_config_versions, match_awards, badge_rules, badge_awards; revision-aware unique award keys |
| Broadcast | packages, package_versions, package_assets, match_theme_assignment, overlay_outputs(token hash), broadcast_devices, pairing_challenges, replay_sessions, replay_commands; scoped access and one active replay per match |
| Social | follows(unique follower/followee), blocks, mutes, favourites, posts, comments, reactions, groups, discovery_preferences, reports, notifications |
| Store | products, orders, order_items, entitlements; no paid entitlement from demo checkout |
| WhatsApp | whatsapp_accounts, whatsapp_provider_configs, whatsapp_auth_state, whatsapp_routing_rules, whatsapp_templates, whatsapp_template_mappings, whatsapp_messages, whatsapp_message_attempts, whatsapp_delivery_events, whatsapp_automation_rules, whatsapp_consents; encrypted secrets, unique event/provider receipt keys |
| Operations | notification_outbox, job_leases, audit_logs, migration_ledger, idempotency_records |

## Permissions
Public read: published tournament, scorecard, public profile. User: own account, follows and claims. Team owner/manager: own team and authorised roster. Captain: authorised registration. Organiser/staff: own tournament, fixtures, registration review and assignments. Assigned scorer with active lease: match scoring. Official: own assignment. Broadcaster: assigned match graphics/replay. Device: scoped replay commands only. Platform admin: explicitly granted operation permissions, audited. Every endpoint enforces resource policy server-side, not just UI. Block cross-tenant IDs and private field leakage.

## API v1 route inventory
All paths relative to `/api/v1`; use existing route adapters where appropriate.
| Domain | Routes |
|---|---|
| Auth | POST /auth/otp/send, /auth/otp/verify, /auth/otp/resend, /auth/onboarding, /auth/refresh, /auth/logout, /auth/logout-all, /auth/phone/change; GET /auth/sessions; DELETE /auth/sessions/:id |
| Profile | GET/PATCH /me; GET /players/:id; POST /players/claims; GET /me/teams, /me/assignments |
| Teams | GET/POST /teams; GET/PATCH /teams/:id; POST /teams/:id/invitations, /teams/:id/join; PATCH /teams/:id/members/:id; POST /invitations/:token/accept |
| Tournaments | GET/POST /tournaments; GET/PATCH /tournaments/:id; POST /tournaments/:id/publish, /registration/open, /registration/close (under tournament); GET/POST /tournaments/:id/registrations; PATCH /tournaments/:id/registrations/:id; POST /tournaments/:id/fixtures/preview, /fixtures/publish; GET /tournaments/:id/standings, /mvp |
| Matches | GET/POST /matches; GET/PATCH /matches/:id; POST /matches/:id/lease, /handover, /commands, /finalise, /corrections; GET /matches/:id/scorecard, /stream, /mvp, /awards |
| Officials | GET/POST /officials (scoped); POST /matches/:id/officials; POST /assignments/:id/accept or /decline |
| Broadcast | GET/POST /packages; POST /packages/:id/publish; PATCH /matches/:id/theme; POST /matches/:id/outputs, /pairing, /replay; DELETE /devices/:id; WSS existing /api/replay/bridge |
| Social | GET /discovery, /feed, /notifications; POST/DELETE /users/:id/follow; POST /posts, /reports; POST /notifications/read |
| Store | GET /products, /me/orders, /me/entitlements; POST /orders only for approved checkout workflow |
| Admin WhatsApp | GET /admin/whatsapp/overview, /accounts, /messages, /analytics, /audit-logs; POST /accounts (under prefix), /accounts/:id/connect, /restart, /disconnect, /test; GET /accounts/:id/status, /qr; PATCH /accounts/:id; GET/PATCH /routing, /otp-settings, /automations; GET/POST /templates; PATCH /templates/:id; POST /messages/:id/retry (non-OTP) |
| Webhook | GET/POST /webhooks/whatsapp/meta (verification and signed events) |

Nested shorthand above must be expanded in OpenAPI. Public GETs return allowlisted projections; admin and private routes require auth. Cursor pagination with stable tie-break ID, max limit. Error shape `{error:{code,message,requestId,details}}`; 401 unauthenticated, 403 denied, 409 conflict, 422 invalid rule, 429 rate limited, 503 provider unavailable. No sensitive error details.

## Scoring command example
```json
{"commandId":"uuid","expectedRevision":42,"leaseEpoch":3,"type":"DELIVERY","payload":{"strikerId":"p1","nonStrikerId":"p2","bowlerId":"p3","batRuns":4,"extras":[],"dismissal":null}}
```
Lock match row, verify lease and revision, dedupe command before revision rejection, validate reducer, append event, update projection/revision and outbox in one transaction. Return committed revision and snapshot/delta. Duplicate identical command returns original result; different payload with same ID rejects. Conflict returns current revision and reconciliation instructions. SSE event includes eventId, matchId, revision, type, schemaVersion, committedAt and public payload. Never emit speculative score to viewers.

## Migration sequence
Inventory tables, orphan rows, duplicate phones, tournament names, team ownership, active matches and legacy sessions. Backup and restore rehearsal. Add nullable columns/new tables, backfill only deterministic links, report unresolved rows. Dual-read compatibility, controlled writes, verify counts and score totals, enforce constraints after cleanup. Retire global keys and snapshot mutation after supported clients upgraded; old insecure clients must not retain write access. Preserve uncommitted migration 010 device work. Use migration ledger/checksums and advisory lock on dedicated connection where needed; do not assume transaction pooler session locks persist. No destructive changes without owner approval.
