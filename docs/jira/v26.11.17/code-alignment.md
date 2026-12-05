# code-alignment — ash_surface v26.11.17

Standing: PASS

## Identity
- Path: `/Users/sac/ash_surface`
- Branch at generation: main
- HEAD: 66e2c7219934bee0981d3162442bbeed33864484
- Tracked files: 1708
- Tracked docs markdown: 433

## Build manifests (tracked at the commit above)
- `mix.exs`
- `package.json`
- `Justfile`
- `ggen.toml`
- `.tool-versions`
- `AGENTS.md`
- `README.md`

## Top-level layout (tracked file counts)
- `.`: 22
- `.github`: 6
- `.sa2a`: 1
- `config`: 1
- `conformance`: 29
- `docs`: 438
- `fixture`: 34
- `lib`: 130
- `packages`: 39
- `parity`: 4
- `playground`: 184
- `priv`: 8
- `scripts`: 24
- `semantic`: 1
- `templates`: 1
- `test`: 786

## Prior doc waves
- `docs/jira/v26.11.11`
- `docs/jira/v26.11.12`
- `docs/jira/v26.11.16`

## Falsifiers
- Any tracked path above absent at HEAD, or a count differing from `git ls-files`.
- HEAD sha not equal to or an ancestor of the live HEAD.

## Acceptance
```bash
python3 ~/zcode-cli/scripts/docs_v261117.py validate /Users/sac/ash_surface
```
Expected: exit 0 and `PASS`.

## See Also
- `~/zcode-cli/scripts/docs_v261117.py`
