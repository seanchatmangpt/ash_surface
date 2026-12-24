# ash_surface — Enforcement Signals & Grounded Outreach Brief

- **Repository:** `ash_surface` (`/Users/sac/ash_surface`)
- **HEAD:** `111b7625277d0487c57bdf9d5668796ab1ddb4ec`
- **Recorded Standing:** `BLOCKED` (per [BLOCKED.md](file:///Users/sac/ash_surface/ops/BLOCKED.md), recorded at `f59f98524`, three commits prior to HEAD)
- **Session Verification Scope:** Read-only inspection of source files, docs, tests, and git state. No compilation, `mix test`, `npm test`, commit, or push was executed in this session.
- **Uncommitted Working Tree State:** `.gitignore`, `lib/ash_surface/command_center.ex` (`Standing.valid?/1` validation), and `mix.exs` carry uncommitted local edits (`ash`, `ash_r2rml`, `ash_a2a` version constraints).
- **Machine-Readable Companion:** [signals.json](file:///Users/sac/ash_surface/docs/outreach/signals.json)

> [!NOTE]
> Per `ash_surface` doctrine ([AGENTS.md](file:///Users/sac/ash_surface/AGENTS.md)) and [standing.ex](file:///Users/sac/ash_surface/lib/ash_surface/standing.ex), inspection is not execution. No artifact or signal in this brief is claimed `ALIVE` without an exact-head execution receipt.

## 1. What `ash_surface` Actually Is

`ash_surface` is a manifest-first consumer projection and runtime layer for Ash applications: it reads `%Ash.Info.Manifest{}`, attaches projection metadata only under `custom.ash_surface`, and emits a versioned, content-addressed contract consumed by ordinary JavaScript ES modules (`.mjs` + JSDoc + Zod `4.6.5`, no TypeScript build step or runtime contract) and additional projectors (ARIA, LiveView, Expo, VoiceKiosk).

Core boundary law from [SECURITY.md](file:///Users/sac/ash_surface/SECURITY.md) and [AGENTS.md](file:///Users/sac/ash_surface/AGENTS.md):

- Ash resources, actions, and policies remain the sole authorization and data-model authority.
- Client-side projection checks are projections, never server-side enforcement.
- Post-dispatch uncertainty is a transport outcome (`UNKNOWN_AFTER_DISPATCH`), not a verified standing.

## 2. Verified Enforcement Signal Inventory

| ID | Signal | Enforcement Mechanism | Primary Evidence | Test / Falsifier | Standing |
|---|---|---|---|---|---|
| `AS-SIG-01` | Manifest-first action-set verification | Validates projection profile metadata against exact public `Ash.Info.Manifest` entrypoints; refuses unknown action keys with `{:error, {:unknown_action_profile, ...}}`; computes SHA-256 contract digest | [ash_surface.ex](file:///Users/sac/ash_surface/lib/ash_surface.ex) | [from_manifest_test.exs](file:///Users/sac/ash_surface/test/ash_surface/from_manifest_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-02` | Pre- vs post-dispatch transport fence | Rejects duplicate/unknown/unadmitted transports pre-dispatch; `classify_failure(:post_dispatch, _)` disables fallback; JS runtime settles timeouts/aborts as `TRANSPORT_OUTCOME_UNKNOWN` and aborts pre-dispatch as `DISPATCH_ABORTED_PRE_DISPATCH` | [transport.ex](file:///Users/sac/ash_surface/lib/ash_surface/transport.ex) | [transport_falsifiers_test.exs](file:///Users/sac/ash_surface/test/ash_surface/transport_falsifiers_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-03` | Opt-in idempotency & digest conflict check | Pure `ash_surface.idempotency/1` ledger refuses mismatched-digest key reuse (`{:conflict, :digest_mismatch}`), rejects non-portable floats in request digests, and refuses retry on non-admitted actions (`IDEMPOTENCY_NOT_ADMITTED`) | [idempotency.ex](file:///Users/sac/ash_surface/lib/ash_surface/idempotency.ex) | [idempotency_retry.test.mjs](file:///Users/sac/ash_surface/test/js/idempotency_retry.test.mjs) | `PARTIAL_ALIVE` |
| `AS-SIG-04` | `ZodGuard` lexical allow-list | Confines untrusted `IR.Schema.zod` source text before `.mjs` embedding; allows only documented `z.*` members; denies `constructor`, `prototype`, `call`, `apply`, `bind`, `__*`, and `__proto__`; validates regex flags | [zod_guard.ex](file:///Users/sac/ash_surface/lib/ash_surface/projectors/js/zod_guard.ex) | [decode_boundary_zod_guard_test.exs](file:///Users/sac/ash_surface/test/ash_surface/decode_boundary_zod_guard_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-05` | Null-prototype JS registries & bounded dispatch | Uses `Object.create(null)` for `actions`, `resources`, `bindings`, and per-resource maps; own-property transport lookups; `INVALID_RECONCILE_RESULT` on malformed replies; timer/listener cleanup on `timeoutMs`/`signal` | [ash_surface_runtime.mjs](file:///Users/sac/ash_surface/priv/static/ash_surface_runtime.mjs) | [runtime_hardening.test.mjs](file:///Users/sac/ash_surface/test/js/runtime_hardening.test.mjs) | `PARTIAL_ALIVE` |
| `AS-SIG-06` | Closed standing vocabulary & cross-language drift gate | Enforces `ALIVE`, `PARTIAL_ALIVE`, `BLOCKED`, `BUILD_BROKEN`, `UNSUPPORTED`, plus `REFUSED_<TOKEN>`; rejects bare `:REFUSED` and `:UNKNOWN`; drift test deep-compares Elixir `Vocabulary.to_map/0` against Node `VOCABULARY` | [standing.ex](file:///Users/sac/ash_surface/lib/ash_surface/standing.ex) | [vocabulary_drift_test.exs](file:///Users/sac/ash_surface/test/ash_surface/vocabulary_drift_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-07` | Receipt back-projection with digest check | Pins `authority_boundary: :OBSERVE`; enforces fixed refusal order (subject -> timestamp -> digest); refuses missing timestamp (`:REFUSED_MISSING_TIMESTAMP`) and tampered 64-byte hex `receiptHash`/`receiptRef` (`:REFUSED_RECEIPT_DIGEST_MISMATCH`) | [event_projection.ex](file:///Users/sac/ash_surface/lib/ash_surface/ir/event_projection.ex) | [event_replay_state_test.exs](file:///Users/sac/ash_surface/test/ash_surface/event_replay_state_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-08` | `OBSERVE`-only Obligation / CommandCenter / Health | Raises if an `Obligation` is marked `:resolved` without a non-empty `postcondition_ref`; `CommandCenter` defaults to `:PARTIAL_ALIVE` and `:OBSERVE`; `Health.check_surface/2` reports `:digest_drift` | [obligation.ex](file:///Users/sac/ash_surface/lib/ash_surface/obligation.ex) | [obligation_test.exs](file:///Users/sac/ash_surface/test/ash_surface/obligation_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-09` | Five-section IR codec & digest recomputation | Preserves explicit `null`/`nil` honesty, ignores caller-supplied digests and recomputes SHA-256 over canonical terms, rejects non-JSON-isomorphic terms, validates projector scalar facts | [codec.ex](file:///Users/sac/ash_surface/lib/ash_surface/ir/codec.ex) | [ir_codec_test.exs](file:///Users/sac/ash_surface/test/ash_surface/ir_codec_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-10` | `OBSERVE`-only ARIA live regions & descriptive A2A bridge | Emits ARIA `live` hints only when delegated `authorityBoundary` is `"OBSERVE"`; `A2ABridge` derives agent-card fragments only from compiled `AshA2A` indices (`{:error, :not_compiled}` otherwise); `CastleCapabilityIntake` caps at `:construct` | [aria.ex](file:///Users/sac/ash_surface/lib/ash_surface/projectors/aria.ex) | [aria_projector_test.exs](file:///Users/sac/ash_surface/test/ash_surface/aria_projector_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-11` | No-local-DO bang court & mutation falsifier | Subprocess court injects `Ash.*!` bang calls into scratch copies of `lib/` to verify the tripwire turns red; `ci_falsifier.sh` mutates real subjects, requires guards to fail, restores cleanly, and refuses dirty tracked trees | [ci_falsifier.sh](file:///Users/sac/ash_surface/scripts/ci_falsifier.sh) | [no_local_do_bang_court_test.exs](file:///Users/sac/ash_surface/test/ash_surface/no_local_do_bang_court_test.exs) | `PARTIAL_ALIVE` |
| `AS-SIG-12` | 22-vector conformance corpus & version-sync gate | Indexes 22 golden JSON vectors for cross-language replay; checks agreement across `mix.exs`, `AshSurface.schema_version/0`, `SURFACE_RUNTIME_VERSION`, and projector CalVer headers | [MANIFEST.json](file:///Users/sac/ash_surface/conformance/MANIFEST.json) | [version_sync_test.exs](file:///Users/sac/ash_surface/test/ash_surface/version_sync_test.exs) | `BLOCKED` |

> [!WARNING]
> `PARTIAL_ALIVE` above reflects static inspection alongside the historical baseline cited in [BLOCKED.md](file:///Users/sac/ash_surface/ops/BLOCKED.md) (`5735/5780` pass at `f59f98524`), **not** a fresh test execution in this session. `AS-SIG-12` is explicitly `BLOCKED` due to `B-VERSION-HALF-BUMP`.

## 3. Known Limits & Open Blockers

1. **`B-VERSION-HALF-BUMP` (`BLOCKED`):** [mix.exs](file:///Users/sac/ash_surface/mix.exs) sets `@version "26.11.17"` while [ash_surface.ex](file:///Users/sac/ash_surface/lib/ash_surface.ex) (`@surface_schema_version`), [ash_surface_runtime.mjs](file:///Users/sac/ash_surface/priv/static/ash_surface_runtime.mjs) (`SURFACE_RUNTIME_VERSION`), and [aria.ex](file:///Users/sac/ash_surface/lib/ash_surface/projectors/aria.ex) (`@calver`) remain at `"26.10.8"`. See [BLOCKED.md](file:///Users/sac/ash_surface/ops/BLOCKED.md).
2. **`B-EXT-PACK-CAPSULE-COURTS` (`BLOCKED`):** Standalone `mix test` at `f59f98524` recorded `45` failures and `11` invalid entries, with `39/45` failures and all `11` invalid entries expecting external `ash-extension-pack` artifacts via `ASH_PACK_GENERATED` / `COURT_TRANSFORMER_SOURCE`.
3. **`B-ASH-TS-DIRTY-PARITY` (`BLOCKED`):** Committed `parity/capabilities.json` (`2754` tests / `754` describes / `180` files) drifts against the uncommitted local `~/ash_typescript` checkout.
4. **Dirty tree / unverified HEAD (`PARTIAL_ALIVE`):** `.gitignore`, `lib/ash_surface/command_center.ex`, and `mix.exs` have uncommitted modifications; `ci_falsifier.sh` refuses to run on a dirty tracked tree.
5. **Authorization out of scope (`PARTIAL_ALIVE`):** Server policy enforcement lives strictly in Ash, not in `ash_surface` ([SECURITY.md](file:///Users/sac/ash_surface/SECURITY.md)).
6. **`CommandCenter` standing validation (`LIM-06`, `PARTIAL_ALIVE` — resolved in uncommitted tree):** [command_center.ex](file:///Users/sac/ash_surface/lib/ash_surface/command_center.ex#L66-L68) removed its local `@standings` list, typed `standing: Standing.t()` (line 52), and now validates with `AshSurface.Standing.valid?/1` (rejecting bare `:REFUSED` and `:UNKNOWN`, admitting base standings plus `:"REFUSED_*"` atoms) while preserving `"unknown command-center standing: #{inspect(standing)}"` ([command_center_coverage_test.exs](file:///Users/sac/ash_surface/test/ash_surface/command_center_coverage_test.exs#L25-L26)). Not yet committed or re-executed via `mix test`.
7. **Lexical / structural scope only (`PARTIAL_ALIVE`):** `ZodGuard` is syntactic only (cannot verify runtime behavior of Zod methods or detect invalid JS regex bodies alone). `EventProjection` verifies canonical SHA-256 binding only on 64-byte lowercase-hex `receiptHash`/`receiptRef` values; opaque external references pass unverified.
8. **No built-in idempotency storage (`PARTIAL_ALIVE`):** [idempotency.ex](file:///Users/sac/ash_surface/lib/ash_surface/idempotency.ex) is a pure map ledger. Persistence, expiration, and distributed locking remain the host application's responsibility.

## 4. Grounded Outreach Framing

### Target Audiences

- **Elixir / Ash engineering leads** projecting resources to web, React Native/Expo, or Node consumers without maintaining a parallel RPC/TypeScript contract.
- **Platform reliability and API engineers** concerned about duplicate side effects when HTTP or WebSocket calls time out after reaching the server.
- **Architects building human-in-the-loop or agent-assisted command surfaces** who want UI/observation layers structurally fenced off from actuation authority.

### Concrete Technical Angles to Lead With

1. **Honest post-dispatch uncertainty:** Timeout or disconnect after dispatch produces `UNKNOWN_AFTER_DISPATCH` with automatic cross-transport fallback disabled. Retries require an explicit `ash_surface.idempotency/1` declaration, reconciliation, and matching canonical request digest.
2. **TypeScript-free runtime boundary:** Ships plain executable `.mjs` with JSDoc + Zod `4.6.5`, null-prototype client registries, own-property adapter lookups, and bounded abort/timeout dispatch backed by a 22-vector conformance corpus.
3. **Fail-closed projection boundaries:** `ZodGuard` restricts decoded IR schema source before `.mjs` embedding; `EventProjection`, `Obligation`, `CommandCenter`, and `Health` carry `authority_boundary: :OBSERVE`; `no_local_do_bang_court_test.exs` checks that `lib/` does not call `Ash.*!` bang mutators directly.

### Claims to Avoid (Strict Guardrails)

- Do **not** present the repository as green or `ALIVE` at HEAD while `ops/BLOCKED.md` lists open blockers and tests were not re-run.
- Do **not** imply `ash_surface` enforces server-side authorization or replaces Ash policies.
- Do **not** imply `ZodGuard`, idempotency ledgers, or mutation falsifiers remove the need for security review, penetration testing, incident response, or forensic logging.
- Do **not** advertise TypeScript codegen or `.d.ts` output as a supported contract.

### Recommended Next Step / CTA

Offer a technical walkthrough of the 22-vector conformance corpus ([MANIFEST.json](file:///Users/sac/ash_surface/conformance/MANIFEST.json)), the pre-/post-dispatch transport law ([transport.ex](file:///Users/sac/ash_surface/lib/ash_surface/transport.ex)), and the `ZodGuard` boundary tests ([decode_boundary_zod_guard_test.exs](file:///Users/sac/ash_surface/test/ash_surface/decode_boundary_zod_guard_test.exs))—framed honestly as a reference architecture under active stabilization once the three blockers in [BLOCKED.md](file:///Users/sac/ash_surface/ops/BLOCKED.md) are resolved.
