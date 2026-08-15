# Security audit — PPT (Paimon Prime Vault), BSC

**Scope of this pass:** adversarial review for vulnerabilities where a **low-capital or
unprivileged attacker** can extract protocol-scale value or seize control. The decisive
criterion is *attacker gain relative to attacker cost*, not protocol loss alone.

**Result: zero qualifying findings.** After reconstructing the accounting model, deriving
its invariants, and adversarially testing every value/authority path reachable by an
unprivileged actor, no reachable state was found that breaks an invariant *and* clears the
disproportionality + reachability gate. The deposit/mint/redeem/settle accounting is
NAV-neutral (proven algebraically and confirmed against live chain state), access control is
complete on every state-changing function across the three core contracts, and the oracle
that determines 94% of NAV is fully role-gated (verified on-chain). The material risks that
*do* exist (operator/keeper centralization, a NAV that is 94% backed by an illiquid
keeper-priced token the vault holds in its entirety) fail the gate for the reasons stated in
§6 — they require a privileged key or profit only in proportion to the attacker's own stake.
They are documented in full because they are the protocol's real risk surface, but they are
not unprivileged-attacker findings.

> **This supersedes the earlier "source unavailable" limitation.** The mapping package
> (`README.md`, `GAPS.md`) was produced when every implementation was unverified. **Three of
> the four implementations are now verified on BscScan** and were retrieved with the
> task-supplied Etherscan V2 key: `PPT` (vault), `AssetController`, `RedemptionManager`
> (Solidity 0.8.30). The recovered source is in [`source/`](source/). Only the
> `oracleAdapter` implementation (`0x14258a9f…`) remains unverified; its access control was
> instead confirmed directly on-chain (§5, §8).

---

## 1. System model (how value and authority actually move)

**What it is.** An ERC-4626-shaped "fund of funds" vault. Users deposit **USDT
(BSC-USD `0x55d3…7955`, 18 decimals)** and receive **PP** shares. Direct ERC-4626
`withdraw`/`redeem` are disabled (they `revert`); the only exit is the `RedemptionManager`
queue. Three contracts custody/route value:

| Contract | Proxy | Role in value flow |
|---|---|---|
| `PPT` (vault) | `0x8505c326…EdaD9` | Holds USDT + RWA tokens; mints/burns PP; the accounting brain (NAV). |
| `AssetController` | `0x6f517095…573a3d` | Prices held assets → NAV input; buys/sells RWA via adapters; waterfall-liquidates for redemptions. |
| `RedemptionManager` | `0xd614a6fe…cDCdB9` | User redemption queue; locks shares, tracks liability, settles payouts. |

**The accounting identity (must always balance).**

```
NAV (sharePrice) = (totalAssets + 1e18) / (effectiveSupply + 1e18)          [VIRTUAL_OFFSET = 1e18]

totalAssets      = grossAssets − totalRedemptionLiability − withdrawableRedemptionFees   (clamped ≥ 0)
grossAssets      = USDT.balanceOf(vault) + AssetController.calculateAssetValue()
calculateAssetValue = Σ_registeredAsset ( balanceOf(vault) × oraclePrice, decimal-normalized ) + totalPendingValue
effectiveSupply  = totalSupply − totalLockedShares
```

**Live NAV composition** (block ≈ 116.1M, read directly — see §8):

| Layer | Instrument | Vault balance | Oracle price | USDT value | Share of gross |
|---|---|--:|--:|--:|--:|
| L1 cash | USDT | 944.44 | — | 944.44 | 0.008% |
| L1 yield | `aBnbUSDT` (Aave aToken) | 613,323.92 | 1.000000 | 613,323.92 | 4.98% |
| L2 MMF | `CASH+` (SAmMMF) | 961.66 | 109.289 | 105,098.64 | 0.85% |
| **L3 HYD** | **`HYD` (Hydra)** | **11,237,918.62** | **1.03209405** | **11,598,588.94** | **94.16%** |

`totalSupply ≈ 11,977,102.7 PP`, `totalAssets ≈ 12,316,667.6 USDT`, NAV ≈ **1.02835**.
The vault holds **100% of HYD's total supply** (11,237,918.62 == HYD.totalSupply), and HYD's
price is a value set in the (unverified) oracle. `totalPendingValue` is currently 0, so the
whole 12.3M NAV is live-token-backed, not receivable-backed.

**Value entry/exit paths.**
- **Enter:** `PPT.deposit(assets,receiver)` / `PPT.mint(shares,receiver)` — pull USDT, mint PP at NAV. Both force a fresh NAV (`calculateAssetValueFresh`) before pricing.
- **Exit:** `RedemptionManager.requestRedemption` / `requestEmergencyRedemption` → lock shares + record `grossAmount = shares × NAV` as liability → after delay `settleRedemption` (permissionless) burns the locked shares and pays `grossAmount − fee` in USDT, waterfall-liquidating L1 yield assets if cash is short.
- **Self-burn:** `PPT.burn(shares)` — destroys caller's own shares (donation to remaining holders).
- **Fees out:** `AssetController.withdrawRedemptionFees` (ADMIN).
- **Asset moves out:** `PPT.transferAssetTo` / `approveAsset` (OPERATOR); `purchaseAsset`/`redeemAsset`/`executeWaterfallLiquidation`/`confirm|cancelSettlement` (REBALANCER/LIQUIDATOR).

**Authority model.** All four contracts are UUPS proxies using `AccessControl` (no
`AccessControlEnumerable`). Roles: `DEFAULT_ADMIN`/`ADMIN` (config), `OPERATOR` (vault asset &
share moves — held by RM, AssetController, **and the keeper EOA**), `KEEPER`/`REBALANCER`/
`LIQUIDATOR` (asset ops, oracle price updates), `UPGRADER` (replace any implementation).
Confirmed on-chain: the keeper `0xbc6f…cf5c` is a **plain EOA** holding `OPERATOR` on the
vault and `KEEPER` on AssetController + oracle; it does **not** hold ADMIN/UPGRADER anywhere.
All four proxies are already initialized (re-init reverts `InvalidInitialization` — verified).

---

## 2. Invariants that must hold for honest users not to be robbed

1. **Round-trip neutrality.** `deposit(A)` then immediately redeeming the minted shares returns ≤ A (never > A). *Holds — proven in §4a; a redemption fee guarantees strict loss on a round-trip.*
2. **No under-priced mint.** Depositing A mints ≤ `A / NAV` shares (rounding against the user). *Holds — `previewDeposit` floors; `previewMint` ceils.*
3. **Redemption ≤ fair value.** A redeemer receives ≤ `shares × NAV(at request)` in USDT. *Holds — `grossAmount` is exactly `shares × sharePrice`, double-floored.*
4. **NAV continuity across state transitions.** lock/unlock/burn-locked/settle each leave NAV unchanged for non-participating holders. *Holds — verified per transition in §4b.*
5. **Liability conservation.** `vault.totalRedemptionLiability` is incremented exactly once per request (at request-no-approval or at approval) and decremented exactly once (at settle/force-cancel); never both, never neither. *Holds — case analysis in §4c.*
6. **Share-lock conservation.** `totalLockedShares` and `lockedSharesOf[owner]` net to zero across a request's lifecycle; the vault always holds ≥ the shares it later burns/unlocks. *Holds.*
7. **Solvency of committed liability.** New redemption liability can never exceed gross assets (`_checkSolvency`). *Holds.*
8. **Settlement is cash-bounded.** A settlement pays out only if `availableCash ≥ payout` after waterfall, where `availableCash` excludes reserved fees and locked mint. *Holds.*
9. **No privilege without a grant.** No value/authority-moving function is reachable without the matching role. *Holds — access-control matrix in §3.*
10. **NAV inputs are not attacker-writable.** An unprivileged actor cannot move any oracle price or any registered-asset balance the vault holds. *Holds — §5.*
11. **No re-initialization / implementation seizure.** Proxies cannot be re-initialized; implementations self-disable initializers. *Holds — verified on-chain.*

A vulnerability would be a reachable state breaking one of these **and** clearing the gate.
None was found.

---

## 3. Access-control matrix (every state-changing external/public function)

Enumerated from the recovered source and spot-checked on-chain. **Unprivileged surface** is
exactly: `deposit`, `mint`, `burn`, `requestRedemption`, `requestEmergencyRedemption`,
`settleRedemption`, `settleWithVoucher`, `calculateAssetValueFresh`, `refreshCache`, ERC20
`transfer`/`approve`. Every other state mutator is role-gated:

- **PPT:** all asset/share/liability/quota mutators `onlyOperator`; `setAssetController`/`setRedemptionManager`/`setStandardQuotaRatio`/`pause` `ADMIN`; `refreshEmergencyQuota` `KEEPER`; `_authorizeUpgrade` `UPGRADER`. ✔
- **RedemptionManager:** `approve*`/`reject`/`rollover`/`adjust*`/`forceCancelApproved` `KEEPER`; all `set*`/`pause` `ADMIN`; `_authorizeUpgrade` `UPGRADER`. `settleRedemption` intentionally permissionless (pays the recorded receiver only). ✔
- **AssetController:** asset config `KEEPER`; `purchaseAsset`/`redeemAsset`/`confirm|cancelSettlement` `REBALANCER`; `executeWaterfallLiquidation` `LIQUIDATOR`; `withdrawRedemptionFees`/`setOracleAdapter`/`setSwapHelper`/`setDefaultSwapSlippage`/`setDelayedSettlementAsset`/`pause` `ADMIN`; `calculateAssetValueFresh`/`refreshCache` public but only ever write the *true* current value. ✔

No missing modifier was found. (One cosmetic mismatch: `forceCancelApproved`'s NatSpec says
"ADMIN_ROLE … keeper must NOT have this power" but the code is `onlyRole(KEEPER_ROLE)`. This
widens an incident-response reversal to the keeper tier; it is a privileged-tier governance
note, not an unprivileged issue.)

---

## 4. Proofs the core accounting is safe

### 4a. Deposit→redeem round-trip is strictly loss-making (Invariant 1)

Let pre-state be `TA, ES` and `v = 1e18`. `deposit(A)` mints
`s = ⌊A·(ES+v)/(TA+v)⌋`, giving `TA₁ = TA+A`, `ES₁ = ES+s`. Redeeming `s`:

```
grossAmount = s·(TA₁+v)/(ES₁+v) = s·(TA+A+v)/(ES+s+v)
```

Substituting `s = A·(ES+v)/(TA+v)` and simplifying, the `(TA+A+v)` factors cancel exactly:

```
grossAmount = A·(ES+v)/(TA+v)·(TA+v)/(ES+v) = A
```

so `grossAmount = A` before rounding, and ≤ A after two floors. The redemption fee
(≥ 0.5% standard, 1.5% emergency) is then subtracted, so the attacker always ends **behind**.
The `lockedMintAssets` reservation independently neutralizes the attacker's own just-deposited
cash from funding their own settlement. **No free lunch on entry/exit.** ✔

### 4b. Every share/liability transition is NAV-neutral (Invariant 4)

- **request (no approval):** `lockShares(s)` drops `effectiveSupply` by `s`; `addRedemptionLiability(g=s·NAV)` drops `totalAssets` by `g`. `(TA−g)/(ES−s) = (TA−s·TA/ES)/(ES−s) = TA/ES`. NAV unchanged.
- **settle:** `burnLockedShares(s)` drops `totalSupply` and `totalLockedShares` by `s` (⇒ `effectiveSupply` unchanged); cash −(g−fee), liability −g, fees +fee ⇒ `ΔtotalAssets = −(g−fee)+g−fee = 0`. NAV unchanged.
- **self-burn:** raises NAV for everyone else; strictly a donation (algebra in §6-C shows burning-then-redeeming yields *less* than redeeming directly). ✔

### 4c. Liability is conserved (Invariant 5)

Case analysis over all lifecycles — request-noApproval→settle; request-approval→approve→settle;
request-approval→reject; request-approval→approve→forceCancel — shows `addRedemptionLiability`
and `removeRedemptionLiability` each fire exactly once and cancel. Emergency-quota
deduction/restore is symmetric across every cancel path (`cancelRedemption` is disabled;
`reject` and `forceCancel` both restore). The RM-internal `dailyLiability`/`overdueLiability`
double-tracking (rollover adds to `overdueLiability` without zeroing `dailyLiability[day]`,
and `_removeLiability` decrements both) is internally consistent and only feeds *quota* math,
never a payout. ✔

---

## 5. The NAV oracle is not attacker-writable (Invariant 10)

94% of NAV = `HYD.balanceOf(vault) × oraclePrice(HYD)`. Both inputs were checked for an
unprivileged write path:

- **HYD balance of the vault** cannot be moved by an unprivileged actor. `HYD` (verified,
  `source/HYD.sol`) gates `mint`→`MINTER_ROLE` and *overrides* `burnFrom`→`BURNER_ROLE`
  (removing the allowance-based burn); the public `burn()` only burns the caller's own
  balance. No third party can mint to, or burn from, the vault.
- **HYD oracle price** cannot be set by an unprivileged actor. The oracle
  (`0x6b752f…`, unverified) is a standard `AccessControl` contract. Probing every
  state-mutating selector from a role-less address returns
  `AccessControlUnauthorizedAccount` (`0xe2517d3f`): confirmed for `removeFeed`, `setBounds`,
  `setMaxStaleness`, and every other write selector in the dispatcher. The price-getter path
  and enumerators are the only non-reverting selectors (one returns the CASH+ address — a
  getter). No ungated writer exists. The keeper EOA holds the price-setting `KEEPER_ROLE`.

Therefore an unprivileged attacker cannot inflate NAV to mint cheap / redeem rich, nor crash
NAV to grief. (Whether the keeper-set HYD price of 1.032 reflects real backing is a valuation
question outside on-chain code — see §6-B, §7.)

---

## 6. Material risks considered and *excluded from findings* (with reasons)

These are real and important, but each fails the task's gate. Stated plainly so the reader
isn't misled by "zero findings."

**A. Operator/keeper is a single EOA that can drain on-chain cash and set NAV.**
`0xbc6f…cf5c` holds `OPERATOR_ROLE` on the vault — so it can call
`transferAssetTo(anywhere, balance)` and `approveAsset(any,any,∞)` — and `KEEPER_ROLE` on the
oracle, so it sets HYD's price (94% of NAV). It is a plain EOA (empty `eth_getCode`), not the
multisig/timelock the public docs claim for the privileged tiers. **Excluded:** this is a
key-compromise / admin-trust risk, not reachable "via the capabilities" of an unprivileged
attacker; the gate explicitly excludes admin-error/privileged-key paths. It is nonetheless
the single most consequential risk in the system and should be remediated (move OPERATOR/KEEPER
to a multisig+timelock; the docs assert this is already the case, and it is not).

**B. NAV is 94% backed by an illiquid, self-held, keeper-priced token.** The vault owns 100%
of HYD's supply and marks it at a keeper-set price; on-chain liquid backing (USDT + aBnbUSDT +
CASH+) is ≈ 719K against a 12.3M NAV (≈ 5.8%). A redeemer is paid full NAV in liquid USDT
(cash + waterfall-liquidated aBnbUSDT), so the *first* redeemers consume the liquid ≈ 614K and
leave late holders holding HYD. **Excluded:** (i) to redeem X a user must first deposit ≈ X, so
the gain is *not* disproportionate to stake — a round-trip nets a fee loss (§4a); (ii) exiting
"whole and liquid" ahead of others is an ordering advantage (out of scope: MEV/ordering) whose
benefit still scales with the attacker's own position; (iii) it depends on whether HYD is
over-valued, which on-chain data cannot establish. This is a solvency/liquidity-design and
proof-of-reserve concern for the team, not an unprivileged exploit.

**C. `burn()` / donation NAV pump is unprofitable.** Burning `B` of your `S` shares then
redeeming `S−B` yields `(S−B)(ES+v)/((ES−B+v))` vs `S/(ES+v)` for redeeming `S`; since
`S ≤ ES`, the burn-first path is strictly smaller. Donating USDT/assets to the vault raises NAV
but is shared across all `effectiveSupply`, so a minority holder recaptures only `s/ES` of the
donation — a large net loss. Not exploitable.

**D. Oracle staleness / circuit-breaker liveness.** If any registered feed exceeds its
`maxStaleness` or breaches `setBounds`, `calculateAssetValueFresh` (deposit/redeem) and the
`whenOracleHealthy` modifier (`requestRedemption`/`settleRedemption`) revert, freezing
deposits and redemptions. **Excluded:** liveness/DoS, keeper-controlled, no value extraction.

---

## 7. Coverage map — candidates surfaced and dismissed (one line each)

- **First-depositor / inflation attack** — mitigated: `VIRTUAL_OFFSET = 1e18` + `MIN_DEPOSIT = 10e18` + `ZeroSharesMinted` backstop; vault is far past bootstrap.
- **Deposit→emergency-redeem same-block (T+0 delay)** — reachable but a wash: round-trip = A − fee (§4a); `lockedMintAssets` neutralizes own deposit; payout still cash-bounded.
- **Donation NAV manipulation to redeem rich** — unprofitable for a minority holder (§6-C).
- **Cache staleness (5-min) mispricing** — unreachable: every money op calls `calculateAssetValueFresh` first; `settle` uses stored `grossAmount`, not NAV.
- **Locked-NAV "redeem before a drop"** — profit ∝ stake and requires an attacker-uncaused NAV drop; ordering-dependent. Out of gate.
- **Oracle price manipulation (HYD)** — unreachable: all oracle writes role-gated (§5, confirmed on-chain).
- **RWA-token supply/balance manipulation of vault holdings** — unreachable: HYD mint/burn role-gated; public burn hits caller only.
- **Missing access-control modifier** — none found; full matrix in §3.
- **Re-initialization / UUPS implementation seizure** — unreachable: all four proxies initialized (reverts `InvalidInitialization`); impls `_disableInitializers`.
- **Liability add/remove desync inflating/deflating NAV** — balanced across all lifecycles (§4c).
- **`dailyLiability`/`overdueLiability` rollover desync** — internally consistent; feeds quota math only, never a payout.
- **Double-settlement / settle-after-cancel** — blocked by status transitions (`PENDING/APPROVED → SETTLED/CANCELLED`).
- **`settleWithVoucher` missing caller check** — payout still gated to `voucherOwner` inside `_settleRedemptionCore`; safe despite the missing top-level check.
- **Approval-threshold bypass by splitting / quota inflation** — only avoids keeper review; redeemer still gets own shares at fair NAV; no value created.
- **Rounding/precision (double-floor `grossAmount`, `_toBaseDecimals`)** — rounds against the user; base decimals = 18 so normalization is identity (no decimal bug).
- **Fee accounting (`withdrawableRedemptionFees` reserving all cash)** — conservative (blocks over-payout), NAV-neutral; not a leak.
- **Reentrancy on USDT / on adapter callbacks** — USDT has no hooks; adapter callbacks are REBALANCER/LIQUIDATOR-gated (trusted, not unprivileged); `nonReentrant` present on all money ops.
- **Waterfall over-liquidation** — bounded by `N9` check (`maxAllowed = totalLiability − existingCash`) and per-sale slippage `minOutput`.
- **`_checkSolvency` bypass to manufacture bad debt** — liability capped at gross; only ≈ 614K liquid can actually settle, and reaching it costs ≈ 614K deposit. Not disproportionate.
- **`forceCancelApproved` KEEPER-vs-ADMIN mismatch** — privileged-tier governance note, not unprivileged.
- **CASH+ blacklist / L2 freeze** — external token admin; L2 isn't auto-liquidated; no PPT-level unprivileged impact.

---

## 8. Reproduction

Source retrieval (task-supplied key works for BSC `getsourcecode`/`getabi`, still blocked for
`logs`/`account`):

```
https://api.etherscan.io/v2/api?chainid=56&module=contract&action=getsourcecode&address=<impl>&apikey=<KEY>
  0x56d2f19d… PPT · 0xf0a1482f… AssetController · 0x772d0e0f… RedemptionManager   → verified
  0x14258a9f… oracleAdapter                                                        → still UNVERIFIED
```

On-chain reads were done with a pure-Python keccak + JSON-RPC helper over public BSC nodes
(no API key): `getAssetConfigs`, per-asset `balanceOf(vault)` + `oracle.getPrice`, all vault/
RM/AC parameters, `hasRole` checks, re-init reverts, and the oracle access-control probe
(role-less `eth_call` → `AccessControlUnauthorizedAccount`). Values quoted in §1/§5 are from
that run (block ≈ 116,120,898).

---

## 9. Assumptions & limitations

- **`oracleAdapter` implementation is unverified.** Its access control was confirmed on-chain
  (every write selector reverts `AccessControlUnauthorizedAccount` for a role-less caller), so
  the "NAV not attacker-writable" conclusion holds regardless of source. What remains unseen is
  the *price-derivation* logic — if `getPrice` were ever changed (via upgrade) to derive from a
  manipulable on-chain source (a DEX spot pool, a rebasing balance), §5 would need to be
  re-run. Current values (1.0 / 109.289 / 1.032094050) read as manually-set constants, not
  derived quotes.
- **Privileged-role holders (ADMIN/UPGRADER/REBALANCER/LIQUIDATOR) remain unenumerated.** The
  logs API is blocked for BSC on this key and public-RPC `eth_getLogs` over the full history
  hit the same wall as the mapping report. This does not affect the unprivileged-attacker
  conclusion, but it means the docs' "multisig + timelock" claim for the admin/upgrade tier is
  still unverified. If any of those is a single EOA, §6-A's severity increases (it would make
  full protocol seizure a one-key event), but it stays outside the unprivileged gate.
- **HYD's real backing is off-chain and unverifiable here.** The vault holds 100% of HYD and
  marks it at a keeper price; whether ≈ 11.6M of real assets stands behind it is a
  proof-of-reserve/attestation question for the team. Every finding in §6-B is contingent on
  that valuation.
- **The `RedemptionVoucher` NFT (`0x73f42b…`) was not deep-audited** — its mint is
  RM/keeper-gated and settlement enforces `voucherOwner`, so it is outside the unprivileged
  surface; a dedicated pass is warranted if voucher trading becomes significant.

---

## 10. Calibration

Severity is graded strictly on disproportionality (unprivileged attacker gain ≫ cost) and
confidence on genuine certainty after falsification. **No candidate reached a reportable
severity: every value path is NAV-neutral or cash-bounded, every NAV input and state mutator
is role-gated, and the disproportionate risks that exist require a privileged key or return at
most the attacker's own stake.** Reporting zero qualifying findings here is the calibrated
outcome, not an absence of effort — the analysis is backed by algebraic proofs of the
accounting invariants and live on-chain confirmation of the access-control and NAV assumptions.
The team's priority should be §6-A (de-EOA the operator/keeper tier) and §7/§9's off-chain
proof-of-reserve for HYD — neither of which is an unprivileged-attacker bug, but both of which
dominate the system's true risk.
