# Documentation

## Start here

1. [`../AGENTS.md`](../AGENTS.md) — repository rules.
2. [`HANDOVER.md`](HANDOVER.md) — current objective, architecture, verified /
   unverified status, verification commands, pending inputs.
3. [`REALNESS.md`](REALNESS.md) — honesty ledger: what is real, derived,
   inferred, unverified, or removed.
4. [`UX_AUDIT.md`](UX_AUDIT.md) — current UI audit, duplicates, stale copy,
   defects, consolidation roadmap, implementation status.

## Current product

| Doc | Purpose |
|---|---|
| [`PRODUCT.md`](PRODUCT.md) | Shipped feature inventory and user flows. |
| [`USER_MANUAL.md`](USER_MANUAL.md) | What each tab/page does. |
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | Code layers, data flow, native bridges. |
| [`API_REFERENCE.md`](API_REFERENCE.md) | Public Dart API index. |
| [`PERSISTENCE.md`](PERSISTENCE.md) | Local keys, schema, cache, retention. |
| [`DATA_FEATURES.md`](DATA_FEATURES.md) | Export / import / retention / AI report history. |
| [`DEVICE_FEATURES.md`](DEVICE_FEATURES.md) | Band controls, reminders, power, inferred frames. |
| [`TEST_PLAN.md`](TEST_PLAN.md) | Verification commands and coverage; no stale test counts. |
| [`REALNESS.md`](REALNESS.md) | Verified vs unverified claims. |

## Protocol reference

Reverse-engineering references, not current user documentation:

- [`RE_H59_PROTOCOL.md`](RE_H59_PROTOCOL.md) — H59 BLE wire protocol.
- [`RE_VENDOR_SDK.md`](RE_VENDOR_SDK.md) — vendor SDK recovered API/protocol.
- [`RE_QWATCH_PROTOCOL.md`](RE_QWATCH_PROTOCOL.md) — QWatch Pro protocol.
- [`RE_SDK_PDF.md`](RE_SDK_PDF.md) — SDK PDF extracted reference.
- [`PORT_OPENH59.md`](PORT_OPENH59.md) — OpenH59 → Dart port notes.

Some reverse-engineering notes reference artifacts or features not shipped in
this app. **Code + `REALNESS.md` win.**

## Removed history

Old critiques, review rounds, roadmaps, feature-parity lists, implementation
plans, work logs, removed-feature docs, and stale hardware-gate drafts were
removed on 10 Dec 2026 to keep one source of truth per topic. Retrieve anything
needed from Git history instead of maintaining stale copies in `docs/`.

Pre-existing uncommitted deletions in `docs/evidence/` and selected legacy docs
were left untouched; only broken links to them were removed from current docs.
