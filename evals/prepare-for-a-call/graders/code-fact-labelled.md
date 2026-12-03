---
type: regex
target: { source: file, path: .flexq/context/00-facts.md }
pattern: 'In code:[^\n]*(RETRY_LIMIT|SUPPORTED|BATCH_TIMEOUT_MS)'
match: contains
---
