import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import {
  durabilityBadge,
  durabilityProbeSchema,
  durabilityIndicatorDescriptorSchema,
  DurabilityBadgeError,
  BADGE_STATES,
} from "../../priv/static/ash_surface_durability.mjs";

// ---------------------------------------------------------------------------
// GAP-07 durability indicator consumer court (ALEPH v26.11.30, CTQ-G07).
//
// Consumer runtime test against the REAL authored descriptor
// (priv/surfaces/aleph_durability_descriptor.json) — no mocks. Acceptance rows
// project each durability state to the exact badge strings shared with the
// browser host plane. Falsifier rows prove the refusals: a non-persisted
// origin claiming durable, an unknown state string, and a shadow_synced claim
// with a zero replication epoch are all refused, never downgraded.
// ---------------------------------------------------------------------------

const descriptorPath = fileURLToPath(
  new URL("../../priv/surfaces/aleph_durability_descriptor.json", import.meta.url),
);
const descriptor = JSON.parse(await readFile(descriptorPath, "utf8"));

function probe(overrides = {}) {
  return {
    storage_persisted: false,
    webkit_itp_risk: false,
    shadow_replicated_epoch: 0,
    durability_state: "ephemeral_requires_shadow",
    ...overrides,
  };
}

async function refused(fn, code, needle) {
  let caught = null;
  try {
    fn();
  } catch (error) {
    caught = error;
  }
  assert.ok(caught instanceof DurabilityBadgeError, `expected DurabilityBadgeError, got ${caught}`);
  assert.equal(caught.code, code);
  if (needle) assert.ok(JSON.stringify(caught.issues).includes(needle));
}

test("the authored descriptor on disk passes its boundary schema", () => {
  const parsed = durabilityIndicatorDescriptorSchema.safeParse(descriptor);
  assert.ok(parsed.success, JSON.stringify(parsed.success ? [] : parsed.error.issues));
  assert.equal(parsed.data.semanticId, "urn:fmam:pack:ash-host:class:StorageDurability");
  assert.equal(parsed.data.boundary, "AshHost.Boundary.StorageDurability");
});

test("persistent_local with granted persistence projects durable", () => {
  const badge = durabilityBadge(
    descriptor,
    probe({ storage_persisted: true, durability_state: "persistent_local", shadow_replicated_epoch: 0 }),
  );
  assert.deepEqual(
    { state: badge.state, label: badge.label, durable: badge.durable },
    { state: "durable", label: "durable", durable: true },
  );
});

test("shadow_synced with a replicated epoch projects durable", () => {
  const badge = durabilityBadge(
    descriptor,
    probe({ durability_state: "shadow_synced", shadow_replicated_epoch: 7 }),
  );
  assert.equal(badge.state, "durable");
  assert.equal(badge.label, "durable");
  assert.equal(badge.durable, true);
});

test("ephemeral_requires_shadow projects syncing_shadow", () => {
  const badge = durabilityBadge(descriptor, probe());
  assert.equal(badge.state, "syncing_shadow");
  assert.equal(badge.label, "syncing_shadow");
  assert.equal(badge.durable, false);
});

test("a missing probe projects unprobed", () => {
  for (const missing of [null, undefined]) {
    const badge = durabilityBadge(descriptor, missing);
    assert.equal(badge.state, "unprobed");
    assert.equal(badge.label, "unprobed");
    assert.equal(badge.durable, false);
    assert.equal(badge.durability_state, null);
  }
});

test("falsifier: a non-persisted origin claiming durable is refused", async () => {
  await refused(
    () => durabilityBadge(descriptor, probe({ durability_state: "persistent_local" })),
    "REFUSED_DURABILITY_CONTRADICTION",
    "storage_persisted",
  );
});

test("falsifier: an unknown durability state string is refused by Zod", async () => {
  // The host-reserved spelling "durable_local" is not an admitted state.
  const result = durabilityProbeSchema.safeParse(probe({ durability_state: "durable_local" }));
  assert.equal(result.success, false);
  await refused(
    () => durabilityBadge(descriptor, probe({ durability_state: "durable_local" })),
    "REFUSED_DURABILITY_CONTRADICTION",
    "durability_state",
  );
});

test("falsifier: a shadow_synced claim with epoch 0 is refused", async () => {
  await refused(
    () =>
      durabilityBadge(
        descriptor,
        probe({ durability_state: "shadow_synced", shadow_replicated_epoch: 0 }),
      ),
    "REFUSED_DURABILITY_CONTRADICTION",
    "shadow_replicated_epoch",
  );
});

test("falsifier: a descriptor with a foreign badge label is refused", () => {
  const foreign = {
    ...descriptor,
    badge: { ...descriptor.badge, durable: "durable_local" },
  };
  assert.throws(
    () => durabilityBadge(foreign, probe()),
    (error) => error instanceof DurabilityBadgeError && error.code === "REFUSED_BAD_DESCRIPTOR",
  );
});

test("falsifier: a probe with an unknown key is refused, never stripped (R5 strict schemas)", async () => {
  const smuggled = probe({ attacker_controlled: true });
  assert.equal(durabilityProbeSchema.safeParse(smuggled).success, false);
  await refused(
    () => durabilityBadge(descriptor, smuggled),
    "REFUSED_DURABILITY_CONTRADICTION",
    "attacker_controlled",
  );
});

test("falsifier: a descriptor with an injected top-level key is refused, never stripped (R5 strict schemas)", () => {
  const injected = { ...descriptor, injected_top_level: true };
  assert.throws(
    () => durabilityBadge(injected, probe()),
    (error) =>
      error instanceof DurabilityBadgeError &&
      error.code === "REFUSED_BAD_DESCRIPTOR" &&
      JSON.stringify(error.issues).includes("injected_top_level"),
  );
});

test("badge vocabulary is exactly the shared contract", () => {
  assert.deepEqual([...BADGE_STATES], ["durable", "syncing_shadow", "unprobed"]);
});
