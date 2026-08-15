# Adjacent ecosystem contracts (documented, checked for connection, not fetched)

These addresses are named in Paimon Finance's own public documentation as part of the
same product ecosystem as the target vault. Each was checked directly for an actual
on-chain connection to the vault's custody/control graph (token balance held by
vault/assetController/redemptionManager, registered-asset status via
`assetController.getAssetBalance()`, role grants). None were found connected as of
this snapshot, so their bytecode was not pulled into this package - full detail on
what was checked is in `../../graph.json` under `adjacent_ecosystem_checked_not_connected`
and in `../../README.md`.

| Contract | Address | Bytecode present on BSC? |
|---|---|---|
| pSPCX (EIP-3643 SPV token) | `0x6DC9a487bF8Fd047e41AB336003AE6e4FE602646` | Yes (EIP-1967 proxy, impl `0x234eb7b6c83420fe6cb80438e637c017c5603cd6`) |
| xSPCX (shadow/free-transfer variant) | `0x05353Dabf163Fb2fec87f9e0f00f94Eae4AC1631` | Yes (EIP-1967 proxy, impl `0x131a4a3809a749061f82034b137b3e20f688c073`) |
| LaunchpadDrop V4 | `0xea088Af719F3238982823fa5eE1C1FaCb2E0e231` | Yes |
| PaimonBadge (NFT) | `0x48e9a6846D9722599621aF8A6af0F23b0dB8184a` | Yes |
| PointsHubV2 | `0x748560eaCcd4C01FC29b3B5b72d3b8C85B2B5017` | Yes |
| **StakingModule** | `0x80D9b50f4f1ECdd30CD61E400bf8B9b74eC8795f` | **NO - zero bytecode. Documented as live; does not exist on-chain. See GAPS.md #5.** |

Four further contracts the documentation names explicitly but does not give addresses
for (`PaimonTreasury`, `RebalanceStrategyService`, `TokenBridge`, `vePool`) could not
be checked at all for the same reason - see `GAPS.md` #4, which is the single most
important gap in this whole package.
