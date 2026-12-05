# wave-a-slab

Standing: UNVERIFIED

No compile or test was run (coordinator owns gates).

## Changed

- `lib/ash_surface/ir.ex`: `Node.passkey_flag` (default 0, typed); `Tree.walk` passes
  `Map.get(record, :passkey_flag, 0)` (Tree edit beyond the Node struct, required by item 10).
- `lib/ash_surface/projectors/aod_slab.ex`: `row/1` uses `n.passkey_flag`; empty-slab root
  derives intent op, dwell, passkey from the `intent_none` triple; added
  `opcode_value(:intent_art14_approve)`.
- `test/projectors/aod_slab_test.exs`: art14 test (byte 20 == 1, bytes 16..20 == 5000).
- `test/generated_opcodes_drift_court_test.exs`: regex drift court, flunks if module not loaded.

## UNVERIFIED

- Compilation, both test files passing.
- Art14 test assumes row 1 is the record (row 0 is the manifest root from `Tree.from_manifest`).
- Drift regex covers only same-line `constName ; opcode` pairs; style entries use `presetId` and
  multi-line forms, so they are not covered.
