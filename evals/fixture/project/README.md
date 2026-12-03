# ledger-sync

Nightly reconciliation of card-processor payouts against the internal ledger.

## Team

- Maya Chen owns ingest (`src/ingest/`).
- Dev Patel owns reconciliation (`src/reconcile/`).
- Ines Ortega is the finance contact for audit questions.

## How it runs

The processor drops a payout file at 02:30 UTC. Ingest splits it into batches and publishes them to the
`payouts.batches` stream. Reconciliation consumes the stream and writes mismatches to the `recon_mismatch` table.

Endpoints:

- `POST /v1/batches/replay` replays one batch by id.
- `GET /v1/mismatches?since=<date>` lists open mismatches.
