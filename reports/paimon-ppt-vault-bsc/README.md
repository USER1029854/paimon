# Contract security mapping: PPT (Paimon Prime Vault)

**Status: PARTIAL — role-holder resolution pending a background scan. See "What's still missing" below and `data/roles.json`. This package will be updated with a follow-up commit once that data lands.**

Defensive-security graph mapping (not an exploitability assessment) for one target handed over from a discovery step. Produced by walking the full on-chain graph — everything the target depends on, and everything that holds power over it — and recording live chain state alongside whatever code could be recovered.

## Target, as given

- **Contract address:** `0x8505c32631034A7cE8800239c08547e0434EdaD9`
- **Chain given by discovery:** Ethereum (etherscan.io link) — **this was wrong.** The address has zero bytecode on Ethereum mainnet. It was located on **BNB Smart Chain (BSC, chainId 56)** after sweeping every EVM chain reachable from this environment. All findings below are on BSC.
- **Identified as:** "PPT" / Paimon Prime Vault, confirmed against Paimon Finance's own public documentation (paimon-finance.gitbook.io) — a custom ERC-4626-shaped RWA vault, matching the discovery step's description exactly.

## How to read this package

- `graph.json` — the full resolved graph in structured form: target → downstream dependencies → proxies resolved to real implementations → upstream authority (roles). Machine-readable, cross-referenced by contract label.
- `data/live_state.json` — every live on-chain value read during this investigation (balances, quotas, pause status, decoded `getVaultState()`), with block context.
- `data/roles.json` — role → current-holder mapping. **Currently pending**, see below.
- `contracts/<name>/eth_getCode_response.json` — raw bytecode as returned by the chain for every contract in the graph.
- `contracts/<name>/selectors.json` — every function selector extracted directly from each implementation's bytecode dispatcher, resolved to a human-readable signature where possible (via 4byte.directory and manual candidate-matching), left as a bare hex selector where not.
- `scripts/` — the actual scripts used (bytecode disassembler, selector-table extractor) for reproducibility.
- `GAPS.md` — explicit list of everything this investigation could not resolve, and what each gap might be hiding.

## Why "complete source code" isn't in this package

It doesn't exist anywhere accessible. Every implementation contract in this graph is **unverified**:

| Contract | Address | Verified on Sourcify? | Verified on BscScan? |
|---|---|---|---|
| vault implementation | `0x56d2f19d5cf0275fb5107a6f3cb451a56aaac0f7` | No | Could not check — see below |
| assetController implementation | `0xf0a1482f74fb481090b54c4bf9387de4170cc67b` | No | Could not check |
| redemptionManager implementation | `0x772d0e0f26074c1f4c74e98c111e3c80511aab6c` | No | Could not check |
| oracleAdapter implementation | `0x14258a9f73993ab364279117f6e7fe589970dd6c` | No | Could not check |

BscScan's own API (accessed through Etherscan's unified V2 endpoint, using the key supplied for this task) returns `"Free API access is not supported for this chain"` for every module (`contract`, `proxy`, `account`, `logs`) on chainId 56 — this key's plan tier does not cover BSC at all, not even read-only source lookups. The BscScan website itself returned HTTP 403 to direct fetches, and an archived-snapshot fallback (web.archive.org) is blocked in this execution environment. So instead of source, this package contains **complete bytecode** for every contract, plus a **full function-selector table extracted directly from each dispatcher** — the most complete picture obtainable without verified source, but not a substitute for it. Where a selector couldn't be resolved to a name, it's listed as a bare hex value with real, callable, unknown behavior — don't read its absence from the "resolved" list as "harmless."

## The graph

```
TARGET PROXY (EIP-1967 minimal proxy, BSC)
0x8505c32631034A7cE8800239c08547e0434EdaD9
  admin slot = 0x0 → UUPS pattern (no separate ProxyAdmin), upgrade gated by UPGRADER_ROLE
  │
  ├─→ implementation: 0x56d2f19d...aac0f7  (15,276 bytes, unverified)
  │     ERC-4626-shaped vault. AccessControl roles: DEFAULT_ADMIN_ROLE, ADMIN_ROLE,
  │     OPERATOR_ROLE, UPGRADER_ROLE. No AccessControlEnumerable.
  │
  ├─→ asset() = USDT (Binance-Peg BSC-USD) 0x55d398326f...197955
  │     NOT a proxy. Sourcify-verified, genuine, matches known-good bytecode exactly.
  │
  ├─→ assetController() = 0x6f5170956132...573a3d  [ALSO an EIP-1967 proxy]
  │     └─→ implementation: 0xf0a1482f74fb...c67b  (23,568 bytes, unverified)
  │           Roles: + LIQUIDATOR_ROLE, KEEPER_ROLE, REBALANCER_ROLE
  │           ├─→ swapHelper() = UNSET (0x0)
  │           └─→ oracleAdapter() = 0x6b752f021749...ea3034  [ALSO an EIP-1967 proxy]
  │                 (found by walking the graph outward — NOT in original discovery data)
  │                 └─→ implementation: 0x14258a9f7399...70dd6c  (9,670 bytes, unverified)
  │                       Roles: KEEPER_ROLE, ADMIN_ROLE, UPGRADER_ROLE, DEFAULT_ADMIN_ROLE
  │                       Multi-feed price registry (getPrice(address)/removeFeed(address))
  │
  └─→ redemptionManager() = 0xd614a6fe8c35...cDCdB9  [ALSO an EIP-1967 proxy]
        └─→ implementation: 0x772d0e0f2607...11AAb6c  (20,128 bytes, unverified)
              vault()/assetController() back-references confirmed consistent.
              151 historical redemption requests (real usage, not dormant).
```

Every proxy in this graph uses the **same custom ~130-byte EIP-1967 minimal-proxy bytecode** — confirmed by disassembly (`scripts/disassemble_minimal_proxy.py`): it `SLOAD`s the standard EIP-1967 implementation slot, masks to 160 bits, and `DELEGATECALL`s. All four implementations were resolved by directly reading that slot (`eth_getStorageAt`), not by trusting any explorer's "read as proxy" label.

## The headline finding: claimed value vs. verified on-chain custody

The vault's own accounting (`getVaultState()`, decoded in `data/live_state.json`) claims:

- `totalAssets()` ≈ **12,316,665.67 USDT**
- Layer 1 (cash, T+0) ≈ 614,266.85
- Layer 2 (money-market, ~T+7) ≈ 105,098.64
- An unnamed third bucket (arithmetically consistent with "Layer 3 / long-duration RWA") ≈ **11,598,588.94** — about 94% of the claimed total

Real, directly-verified USDT holdings across every address in the resolved graph:

- vault: **944.44 USDT**
- assetController: **0**
- redemptionManager: **0**
- the two RWA tokens the protocol's own docs name as Layer-3 backing (pSPCX, xSPCX): **0** held by any of the three, checked directly

**Total verified on-chain backing: ~944 USDT against a ~12.3M claim — about 0.008%.**

This is not, by itself, proof of a problem. Paimon Finance's documentation explicitly describes Layer 3 as "Quarterly+ (T+90 or longer)" settlement backed by off-chain private equity and RWA — meaning a large off-chain-settled gap between on-chain token custody and claimed NAV may be the intended design, not a deviation from it. What this investigation *does* establish, firmly: **no on-chain token evidence for that ~11.6M exists anywhere in the graph this investigation could reach**, including the two specific instruments the protocol names as examples of what backs it. Whether adequate off-chain backing genuinely exists is a question this data cannot answer — it's the boundary where this mapping ends and the audit's own verification (attestations, custodian confirmations, legal review) has to begin.

## Docs-vs-reality checks

The target's official documentation (paimon-finance.gitbook.io) was used only as a source of *claims to verify*, never as a substitute for on-chain confirmation. Two findings from that comparison stand out:

1. **A documented contract doesn't exist.** The docs describe a live "StakingModule" at `0x80D9b50f4f1ECdd30CD61E400bf8B9b74eC8795f` ("PPT staking, 1×–2× boost"). **That address has zero bytecode on BSC right now.** Every other address in the docs' contract table is real and deployed; this one specifically is not. Either it was never actually deployed, was redeployed elsewhere without a docs update, or the docs are stale — any of which is worth the audit confirming directly with the team before trusting anything else in that table.

2. **The protocol's own risk disclosure names an admin-key risk on a contract this investigation could not find.** The docs state plainly: *"An upgrade error or compromised admin key could in principle break the 1:N peg (TokenBridge invariant)."* A "TokenBridge," a "PaimonTreasury," a "RebalanceStrategyService," and a "vePool" are all named in the documentation as real, existing, "intentionally not enumerated" operational contracts — and the docs assert all of them are "managed under multisig + timelock." None of the four could be located: no address is given, and roughly 250 candidate function-name guesses against every unresolved selector across all four implementation contracts (see `contracts/*/selectors.json`) turned up no matching getter. This is the single most important named gap in this package — the protocol itself is the one saying an admin key here is a named risk.

## What's still missing (see `GAPS.md` for the full list)

The most consequential gap: **current holders of every privileged role in this graph are not yet known.** None of the four contracts implement `AccessControlEnumerable`, so the only way to establish "who holds `OPERATOR_ROLE` right now" is to replay the full `RoleGranted`/`RoleRevoked` event history since deployment and net grants against revocations. That requires scanning several million blocks of BSC history — every free RPC/explorer endpoint available in this environment caps historical `eth_getLogs` queries at 5,000–10,000 blocks per call, and BscScan's log API is blocked outright for this chain on the provided key. A background scan for this was launched but has not yet returned usable results as of this commit. **This package will be updated with a follow-up commit once role-holder data is available** — until then, treat every role in this graph as having an unknown holder, including `OPERATOR_ROLE` (direct drain vector via `transferAssetTo`) and `UPGRADER_ROLE` (can replace all logic in the graph).

Everything independently verifiable without that data — the full graph shape, every proxy resolved to real implementation bytecode, every live balance and state value, the docs-vs-reality checks — is complete and captured above.
