# Project Atlas - meeting notes

## 2026-03-04 kickoff
- Goal: replace the ageing patient check-in app used at partner clinics with a single cross-platform app.
- Decision: build the new app with Flutter so one team can ship Android and iOS from one codebase.
- The existing PostgreSQL database stays; no migration to a new database this year.
- Owner: Meera Kulkarni (engineering manager). Design lead: Tomas Reis from the Lisbon office.
- Budget approved: INR 1.8 crore for the first year, including two contract QA engineers.

## 2026-04-15 architecture review
- Offline-first is mandatory because many clinics have unreliable connectivity; check-ins are queued locally and synced when online.
- Sync conflicts are resolved with last-writer-wins per field, except for consent flags, where the most restrictive value always wins.
- Authentication moves to passkeys; SMS one-time passwords stay only as a fallback for older phones.
- Analytics events are sampled at 10 percent to keep data volumes and costs down.

## 2026-06-02 risks and timeline
- Pilot starts with 12 clinics in Pune on 2026-08-01.
- General availability target: 2026-11-15, after the pilot sign-off.
- Top risk: accessibility for elderly patients. Mitigation: minimum touch target of 56 dp and a large-text mode tested with real patients.
- Second risk: Android devices older than five years at reception desks; the team will support Android 8 and newer.
- Weekly status is posted every Friday in the #atlas channel.
