# ast-court-narrow

Standing: UNVERIFIED

## Subject

`/Users/sac/ash_surface/bin/ast_zero_string_court.exs` (edited; no SHA recorded, coordinator owns git).

## Change

- Removed the "any interpolation" ban. Interpolation alone is allowed.
- Flags string, heredoc, charlist and sigil literals, `<>` chains, and `Enum.join` (direct or
  piped) of literals when the static text matches: `<` + letter or `/`, `style=`, `class=`,
  `{` + CSS property, `px;`. Interpolated holes are opaque and never complete a token.
- Scans `.ex` and `.exs`. An empty scan or no arguments exits 3 (REFUSED, not ALIVE).
- `--selfcheck` runs 15 positive controls (including concat, interpolated-concat, join,
  pipe-join, charlist and sigil bypasses) and 5 negative controls. It exits 2 on any miss.
- Kept the `~H`/`~L`/`~E` sigil ban and the banned-module check.

## Not run

No execution this lane (the coordinator owns gates). Needed:
`elixir /Users/sac/ash_surface/bin/ast_zero_string_court.exs --selfcheck`, then a real scan.

## UNVERIFIED

- Selfcheck pass or fail, and any false positives on the existing tree.
- Bare literals carry no line number in the AST, so those hits report the file only.
