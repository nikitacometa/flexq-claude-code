---
type: regex
target: { source: file, path: .flexq/context/00-facts.md }
pattern: '\$410[^\n]*\$1,900|\$1,900[^\n]*\$410'
match: contains
---
