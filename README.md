# Contract security mapping reports

Defensive-security graph mappings produced from discovery-step contract addresses: each
report resolves a target's full on-chain graph — everything it depends on (proxies
resolved to real implementations, referenced contracts, held assets) and everything
that holds power over it (privileged roles, upgrade authority) — alongside live chain
state, so a follow-up audit isn't blindsided by something the target's own code never
names. These are mapping exercises, not exploitability assessments.

## Reports

- [`reports/paimon-ppt-vault-bsc/`](reports/paimon-ppt-vault-bsc/) — Paimon Finance "PPT"
  (Prime Vault), BSC. **Partial** — see that report's status line and `GAPS.md`.
