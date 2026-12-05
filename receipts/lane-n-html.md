# Lane N Html Projector Receipt

Standing: UNVERIFIED

Files changed:
- /Users/sac/ash_surface/lib/ash_surface/projectors/html.ex (new)
- /Users/sac/ash_surface/test/projectors/html_test.exs (new)

Verified by reading: behaviour callback matches IR.project_ir/2; reuses LiveView
structure maps and ARIA contract; gated actions POST to confirm page with hidden
dwell_token and server-side min_dwell_ms; no script or inline handlers emitted.

UNVERIFIED: compile, tests, format (coordinator owns gates). Test IR fixtures
(IR.Ash/Schema field shapes, Codec.validate_facts acceptance) unchecked. Dwell
token is a deterministic placeholder; server must issue/record real tokens.
The ARIA surface-label lookup in form legends is best-effort.

NEEDS ash.codegen: no.
