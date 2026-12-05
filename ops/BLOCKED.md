# BLOCKED (`/Users/sac/ash_surface`)

- **Standing:** `BLOCKED`
- **Subject:** `HEAD f59f98524` (`f59f98524898f130f7466909757b738bb977208d`)
- **Baseline (`V02` / `V06` / `V08`):**
  - `V02` (`mix test`): `5735/5780` pass, `45` failed, `11` invalid, `267` skipped (`ProjectorHardeningTest` x2 fixed cleanly in `E62`)

Human/host/external-only edges. Each item is recorded once.

## B-VERSION-HALF-BUMP: `mix.exs` `@version` bumped to `26.11.17` while surface schema & 45 carriers remain `26.10.8`

- **Observed error:** `test/ash_surface/version_sync_test.exs:39-44` (`mix.exs @version matches the Elixir surface version`) fails because `mix.exs:4` sets `@version "26.11.17"` (landed in `66e2c7219` via `publish-kit/prep.py`, no tag pushed) whereas `lib/ash_surface.ex:18` sets `@surface_schema_version "26.10.8"`, `test/ash_surface/version_sync_test.exs:17` pins `@golden_version "26.10.8"`, and all other 45 version carriers remain at `26.10.8`.
- **Operator options:**
  - **Option A — Complete the CalVer bump to `26.11.17`:** temporarily reset `mix.exs:4` `@version` to `"26.10.8"` so `scripts/bump_version.sh` can self-prove at the old version and rewrite all carriers + regenerate computed goldens cleanly:
    ```sh
    sed -i '' 's/@version "26.11.17"/@version "26.10.8"/' /Users/sac/ash_surface/mix.exs
    bash /Users/sac/ash_surface/scripts/bump_version.sh 26.11.17
    mix test test/ash_surface/version_sync_test.exs
    ```
  - **Option B — Revert `mix.exs` to `26.10.8`:** restore `mix.exs:4` `@version` to `"26.10.8"` to match the rest of the checkout:
    ```sh
    sed -i '' 's/@version "26.11.17"/@version "26.10.8"/' /Users/sac/ash_surface/mix.exs
    mix test test/ash_surface/version_sync_test.exs
    ```
- **Rollback:**
  - After Option A: `git -C /Users/sac/ash_surface checkout -- .` (or `git reset --hard 949bbc44d` before committing).
  - After Option B: `git -C /Users/sac/ash_surface checkout -- mix.exs`.

## B-ASH-TS-DIRTY-PARITY: `parity/capabilities.json` drifts against uncommitted local `~/ash_typescript` checkout

- **Observed error:** `test/ash_surface/parity/inventory_test.exs:103-112` (`committed parity/capabilities.json matches a fresh derivation of the live reference`) fails against `~/ash_typescript`: committed `parity/capabilities.json` records `2754` tests / `754` describes / `180` files, while the live uncommitted `~/ash_typescript` tree derives `2778` tests / `759` describes / `182` files due to 2 untracked `.exs` test files (`test/ash_typescript/rpc/rpc_support_modules_test.exs`, `test/ash_typescript/ts_string_literal_test.exs`) alongside dirty tracked edits.
- **Operator fix & verification command:** Settle the local `~/ash_typescript` checkout (commit/stash/clean per intended upstream state), then regenerate the committed inventory if `~/ash_typescript` should advance:
  ```sh
  git -C ~/ash_typescript status -sb -uall
  mix ash_surface.parity --regenerate-inventory
  mix test test/ash_surface/parity/inventory_test.exs
  ```
- **Rollback:**
  ```sh
  git -C /Users/sac/ash_surface checkout -- parity/capabilities.json
  ```

## B-EXT-PACK-CAPSULE-COURTS: Igniter idempotence + Spark capsule courts require external `ash-extension-pack` artifacts (`39/45` failures + `11` invalid)

- **Observed error:** `mix.exs:38` (`test_pattern: "*_{test,court}.exs"`) loads pack-capsule courts that expect external generated artifacts from `/Users/sac/ggen-marketplace/packs/ash-extension-pack` via `ASH_PACK_GENERATED` / `COURT_TRANSFORMER_SOURCE` (only `test/aex_spark_dead_surface_court.exs` is currently listed in `mix.exs:39` `test_ignore_filters`):
  - **18 Igniter idempotence failures:** `test/notification_extension_igniter_idempotence_court_test.exs`, `test/audit_trail_igniter_idempotence_court_test.exs`, and `test/ash_r2rml_igniter_idempotence_court_test.exs` (`notification_extension.install`, `audit_trail.install`, `ash_r2rml.install` tasks absent without `ASH_PACK_GENERATED/mix/tasks/`).
  - **Spark parity / composition / verifier / transformer withheld capsule courts (`39/45` failures + `11` invalid total across capsule courts):** `test/*_{composition,info_parity,spark_parity,transformer,verifier}_court*.exs` requiring external `ASH_PACK_GENERATED` / `COURT_TRANSFORMER_SOURCE` artifacts from `/Users/sac/ggen-marketplace/packs/ash-extension-pack`.
- **Operator options:**
  - **Option A — Run inside the pack capsule:** supply the materialized pack artifacts from `/Users/sac/ggen-marketplace/packs/ash-extension-pack`:
    ```sh
    ASH_PACK_GENERATED=/path/to/pack/generated mix test
    ```
    (with `COURT_TRANSFORMER_SOURCE=/path/to/persist.ex` when targeting an individual transformer court).
  - **Option B — Exclude external capsule courts in `mix.exs`:** add the pack-capsule court patterns to `mix.exs:39` `test_ignore_filters` (alongside `~r/aex_spark_dead_surface_court\.exs$/`), keeping standalone `mix test` self-contained without external pack artifacts.
- **Rollback:**
  - Option A: unset `ASH_PACK_GENERATED` / `COURT_TRANSFORMER_SOURCE`.
  - Option B: `git -C /Users/sac/ash_surface checkout -- mix.exs`.
