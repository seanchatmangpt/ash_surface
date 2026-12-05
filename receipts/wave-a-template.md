# wave-a-template

Standing: UNVERIFIED

## Files written

- /Users/sac/ash_surface/priv/ggen/surface-opcodes/templates/surface_opcodes.rs.tera
  added `policy_dwell_ms(intent: u16) -> u32` and `policy_passkey(intent: u16) -> bool`
  (match over every intent_bindings row; defaults 0 / false). Existing constants kept.
- /Users/sac/tai-surface/templates/shell/{Cargo.toml,slab.rs,main.rs,webauthn.rs}.tera
  `to:` changed to relative (`shell/Cargo.toml`, `shell/src/slab.rs`, `shell/src/main.rs`,
  `shell/src/webauthn.rs`).

## Query variables (intent_bindings)

const_name, opcode, dwell_floor_ms, passkey_required

## Left in place (tombstones, cannot empty with available tools)

- /Users/sac/tai-surface/templates/opcodes/opcodes.ex.tera
- /Users/sac/tai-surface/templates/opcodes/opcodes.rs.tera

## Validate

Not run (no shell). Coordinator re-runs ggen.
