# Scripts used in this investigation

- `disassemble_minimal_proxy.py` — minimal EVM bytecode disassembler used to confirm the
  EIP-1967 minimal-proxy pattern shared by every proxy in this graph (reads eth_getCode
  JSON response, walks opcodes respecting PUSH-N immediate lengths, prints mnemonics).
  Used to verify, rather than assume, that each proxy actually SLOADs the standard
  EIP-1967 implementation slot and DELEGATECALLs to it.

- `extract_function_selectors.py` — walks an implementation contract's bytecode looking
  for the `PUSH4 <selector> ... EQ` pattern Solidity's function dispatcher uses, and
  extracts the full list of selectors the contract actually responds to. This is how
  every `selectors.json` file in `contracts/*/` was built - directly from bytecode, not
  from any external ABI (none was available - see README's "why no source code" section).

- `eip1967_slots.env` — the three EIP-1967 standard storage slot constants used
  throughout (implementation/admin/beacon), computed from first principles via keccak256
  and cross-checked against two independent implementations (Python pycryptodome and
  Node.js js-sha3) after an early manual-transcription error was caught by exactly this
  kind of cross-check. Worth keeping as a reminder: these 32-byte constants are
  effectively impossible to eyeball-verify; always compute and diff programmatically.

Resolving function selectors to names used two methods, both captured in `data/`:
1. Public lookup against 4byte.directory's signature database
   (`*_4byte_lookup.jsonl`) - a crowdsourced DB, so some matches are noise from
   unrelated contracts that happen to share a 4-byte hash prefix (filtered out where
   the "name" was obviously scam-camouflage boilerplate, e.g. `watch_tg_invmru_*`).
2. Manual candidate-name generation: computing keccak256 selectors for ~250 plausible
   function/role names suggested by context (ERC-4626 conventions, AccessControl
   conventions, and terminology pulled from the protocol's own documentation) and
   checking for a match against the unresolved selector set. Every match found this way
   is noted inline in `graph.json` / `README.md`; everything that didn't match is listed
   as an unresolved hex selector in the relevant `contracts/*/selectors.json`.
