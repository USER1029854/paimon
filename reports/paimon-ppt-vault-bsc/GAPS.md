# Explicit gaps — what this investigation could not resolve

Ordered roughly by how much risk each gap could plausibly be hiding, not by ease of eventual resolution.

## 1. Current holders of every privileged role (all four contracts) — UNRESOLVED, pending

**What's missing:** who currently holds `DEFAULT_ADMIN_ROLE`, `ADMIN_ROLE`, `OPERATOR_ROLE`, `UPGRADER_ROLE` on the vault; `DEFAULT_ADMIN_ROLE`, `ADMIN_ROLE`, `UPGRADER_ROLE`, `LIQUIDATOR_ROLE`, `KEEPER_ROLE`, `REBALANCER_ROLE` on assetController; the admin/upgrader roles on redemptionManager; and `KEEPER_ROLE` plus the admin/upgrader roles on oracleAdapter.

**Why:** none of the four contracts implement `AccessControlEnumerable`. The only way to reconstruct current holders is to replay every `RoleGranted`/`RoleRevoked` event since each contract's deployment and net them out chronologically. That requires scanning roughly 5–6 million blocks of BSC history. Every free RPC endpoint reachable from this environment caps `eth_getLogs` at 5,000–10,000 blocks per call (`drpc.org`: 10,000; `bsc-dataseed`/`defibit`: "limit exceeded" below that; `bsc.publicnode.com`: refuses any query old enough to matter with "Archive requests require a personal token"). BscScan's own log API is blocked outright for chain 56 on the provided key ("Free API access is not supported for this chain"). A background scan was launched to grind through this in ~10,000-block chunks; it has not yet returned usable results.

**What it could be hiding:** this is the whole ballgame. `OPERATOR_ROLE` gates `transferAssetTo` — a direct, unrestricted-destination drain of the vault's USDT. `UPGRADER_ROLE` can replace all logic behind any of the four proxies. If any of these resolve to a plain EOA rather than the "multisig + timelock" the protocol's own docs claim, that is a single private key standing over a $12M+ (claimed) vault. This is exactly the attack shape described in the original task brief: a token whose own code is flawless, drained through a separate entity holding a key and a standing permission — the only way to rule that out is to know who's actually holding these roles right now, not who the docs say should be.

## 2. Historical USDT transfer/approval activity — UNRESOLVED, pending (same background scan)

**What's missing:** where the vault's USDT actually came from and went, over its full history — particularly anything that would explain how `totalAssets()` reached ~12.3M while real custody sits at ~944 USDT.

**Why:** same tooling constraint as above — full history requires the same chunked scan.

**What it could be hiding:** three genuinely different stories produce the same current balance snapshot: (a) legitimate off-chain settlement consistent with the documented Layer-3 design, (b) large `transferAssetTo` calls (OPERATOR_ROLE-gated, confirmed to exist in the bytecode) moving funds to addresses outside this graph, (c) the vault never held anywhere near 12.3M on-chain in the first place and the accounting doesn't reflect real historical inflows. Only the transaction history distinguishes these. This is also the only way to find standing approvals to addresses *outside* the four already checked — the direct allowance checks in this package only rule out approvals among the four known graph members, not to some router or EOA no one has looked at yet.

## 3. Verified source code for all four implementation contracts

**What's missing:** actual Solidity (or Vyper) source for `0x56d2f19d...`, `0xf0a1482f...`, `0x772d0e0f...`, `0x14258a9f...`.

**Why:** unverified on Sourcify (checked directly via API for all four). BscScan API blocked entirely for BSC on the provided key across every module. BscScan website returned HTTP 403 to direct fetch. Wayback Machine archive access is blocked in this execution environment. Every avenue available to this investigation was exhausted.

**What it could be hiding:** roughly 90 function selectors across the four contracts (full lists in `contracts/*/selectors.json`) could not be resolved to a name via bytecode-dispatcher extraction + 4byte.directory + ~250 manually-guessed candidate names. Every one of them is a real, callable function with genuinely unknown behavior. A handful of obvious "classic backdoor" name patterns were tried and ruled out (`sweep`, `rescue*`, `emergencyWithdraw*`, `drain*`, `blacklist`, `seize`, `forceMint`, etc. — none matched), which is *some* negative evidence, but absence of an obvious name is not absence of the capability under an unguessed one.

## 4. Four named-but-unlocated contracts: PaimonTreasury, RebalanceStrategyService, TokenBridge, vePool

**What's missing:** addresses and code for four contracts the protocol's own documentation explicitly names as existing.

**Why:** the docs state outright that "operational and compliance-layer contracts (settlement, treasury, KYC, oracle adapters, redemption infrastructure) are intentionally not enumerated" in public documentation. No address is published for any of the four. Graph traversal from the target found no on-chain reference to them either (no matching getter in any resolved or guessed selector across all four implementation contracts).

**What it could be hiding:** this is the second-most important gap in this package, because the protocol's own risk disclosure — not this investigation's speculation — states: *"An upgrade error or compromised admin key could in principle break the 1:N peg (TokenBridge invariant)."* That is the protocol naming its own admin-key risk on a contract nobody outside the team can currently inspect. `PaimonTreasury` is documented as routing redemption payouts and collecting fees; `RebalanceStrategyService` is documented as controlling the actual L1/L2/L3 rebalancing (the vault's own ratios are, per the docs, "not hard-coded" and set by this contract at runtime). Any of these having a compromised or over-privileged key would sit entirely outside what on-chain graph-walking from the vault can surface, precisely because the vault's code never names them.

## 5. Documented "StakingModule" contract does not exist where documented

**What's missing:** an explanation for why `0x80D9b50f4f1ECdd30CD61E400bf8B9b74eC8795f` — the address the protocol's own docs list for PPT staking — has zero bytecode on BSC right now.

**Why:** could not be resolved without contacting the team; every other documented ecosystem address was confirmed to have real bytecode, so this isn't a systematic addressing error on this investigation's part.

**What it could be hiding:** could be entirely benign (feature not yet launched, docs not yet updated after a redeploy). Could also mean users were directed to approve/interact with an address that no longer does what's documented, or that a staking flow silently changed contracts without any public announcement this investigation could find. Worth a direct confirmation from the team before treating the current docs' contract table as reliable for anything else either.

## 6. `getVaultState()` word[6] (~343.88) and word[8] (0) — unidentified fields

**What's missing:** confirmed names/meaning for two of the nine packed values `getVaultState()` returns. Words 0–4 and 7 were matched with confidence against dedicated getters or clear arithmetic relationships; words 6 and 8 were not.

**Why:** no dedicated getter selector was found (resolved or guessed) that independently confirms either value.

**What it could be hiding:** most likely candidates based on context (a pending-redemption count, an emergency quota currently at zero) are benign, but this is inference, not confirmation. Flagging rather than asserting.

## 7. Full registered-asset list on assetController

**What's missing:** a definitive list of every asset assetController tracks. `getAssetBalance(address)` reverts for any unregistered address, which rules out a handful of tried candidates (BUSD, WBNB, USDC-BSC, pSPCX, xSPCX, PointsHubV2, StakingModule) but doesn't positively enumerate what *is* registered beyond USDT.

**Why:** no "list all assets" getter was found or successfully guessed.

**What it could be hiding:** if assetController tracks assets beyond USDT that this investigation didn't happen to guess the address of, those assets' custody and any privileges over them are entirely outside this package's coverage.

## 8. Exact contract creation date/block

**What's missing:** a precisely-verified deployment date for the target proxy. This investigation used "~178 days since DeFiLlama listing" (from the original discovery data) as approximate context only, padded to ~195+ days for the background log scan's search window — not independently confirmed.

**Why:** binary-searching for the creation block via historical `eth_getCode` failed silently on every free RPC tried — they only serve current/near-recent state, not arbitrary historical blocks, and return an empty result rather than an explicit error for out-of-range historical queries (a real trap: this looks identical to "no code existed yet" unless cross-checked, which is how this was caught here). BscScan's creation-lookup API is blocked for this chain on the provided key.

**What it could be hiding:** low-severity on its own, but it bounds the reliability of the background log scan's coverage — if the true deployment predates the scan's search window, some early role grants or transfers could be missed even once that scan completes.

## 9. Whether any role holder is a genuine multisig/timelock vs. a single EOA

**What's missing:** this is downstream of gap #1 — once (if) holder addresses are known, each needs its own check: is it a contract or an EOA, and if a contract, is it actually a recognizable multisig (e.g. Gnosis Safe) or timelock, with what threshold and signers — or just an arbitrary contract that happens to not be an EOA.

**Why:** blocked on gap #1 resolving first.

**What it could be hiding:** the exact scenario the original task brief called out by name — a protocol's own documentation can say "multisig" while the actual on-chain holder is a single key. Nothing in this package should be read as confirming or denying that claim; it is explicitly unverified.
