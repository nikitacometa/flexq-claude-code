# ADR 0003: stream transport

Status: accepted, 2026-10-06.

## Decision

Use NATS JetStream for the `payouts.batches` stream. Kafka was rejected.

## Reasons

- Running cost: about $410 a month for JetStream against about $1,900 a month for managed Kafka.
- A team of three cannot carry Kafka on-call.
- JetStream gives per-message acknowledgement, which the replay endpoint needs.
