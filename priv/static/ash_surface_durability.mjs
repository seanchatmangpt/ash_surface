import { z } from "zod";

/**
 * GAP-07 durability indicator projection (ALEPH v26.11.30, CTQ-G07).
 *
 * Projects an `AshHost.Boundary.StorageDurability` probe — the consumer
 * boundary described by `priv/surfaces/aleph_durability_descriptor.json` —
 * into the durability badge state shared with the browser host plane:
 *
 *   - `durable`          only when the origin has granted persistent storage
 *                        (`persistent_local` with `storage_persisted === true`)
 *                        or the committed lease is shadow-replicated
 *                        (`shadow_synced` with a positive
 *                        `shadow_replicated_epoch`);
 *   - `syncing_shadow`   every other probed state (including
 *                        `ephemeral_requires_shadow`);
 *   - `unprobed`         before the first probe (`probe === null`).
 *
 * Ordinary executable JavaScript: JSDoc is the static/editor typing surface and
 * Zod is the executable boundary schema. TypeScript is not required, emitted,
 * or consumed. Refusals are typed `REFUSED_*` errors; a contradictory probe is
 * never silently downgraded to a friendlier badge.
 */

/**
 * @typedef {"persistent_local" | "ephemeral_requires_shadow" | "shadow_synced"} DurabilityState
 */

/**
 * @typedef {"durable" | "syncing_shadow" | "unprobed"} BadgeState
 */

/**
 * @typedef {object} DurabilityProbe
 * @property {boolean} storage_persisted
 * @property {boolean} webkit_itp_risk
 * @property {number} shadow_replicated_epoch
 * @property {DurabilityState} durability_state
 */

/**
 * @typedef {object} BadgeProjection
 * @property {BadgeState} state
 * @property {string} label exact badge label carried by the descriptor
 * @property {boolean} durable
 * @property {DurabilityState | null} durability_state null while unprobed
 */

/**
 * Typed refusal. `code` is always `REFUSED_*`; `issues` carries the Zod issues
 * for schema refusals and `detail` names the broken descriptor/probe law.
 */
export class DurabilityBadgeError extends Error {
  /**
   * @param {string} code
   * @param {string} detail
   * @param {Array<{path: string, message: string}>} [issues]
   */
  constructor(code, detail, issues = []) {
    super(`${code}: ${detail}`);
    this.name = "DurabilityBadgeError";
    this.code = code;
    this.detail = detail;
    this.issues = issues;
  }
}

/** @readonly */
export const DURABILITY_STATES = Object.freeze([
  "persistent_local",
  "ephemeral_requires_shadow",
  "shadow_synced",
]);

/** @readonly */
export const BADGE_STATES = Object.freeze(["durable", "syncing_shadow", "unprobed"]);

/**
 * Executable boundary schema for one `StorageDurability` probe.
 *
 * Refusal laws (never downgraded, always `REFUSED_DURABILITY_CONTRADICTION`):
 *   - `persistent_local` requires `storage_persisted === true`;
 *   - `shadow_synced` requires `shadow_replicated_epoch >= 1`.
 *
 * The object schema is strict (Zod `strictObject`): unknown keys are refused,
 * never silently stripped (R5).
 */
export const durabilityProbeSchema = z
  .strictObject({
    storage_persisted: z.boolean(),
    webkit_itp_risk: z.boolean(),
    // unsignedLong on the wire; JS numbers carry it up to 2^53 - 1.
    shadow_replicated_epoch: z
      .number()
      .int()
      .nonnegative()
      .max(Number.MAX_SAFE_INTEGER),
    durability_state: z.enum([
      "persistent_local",
      "ephemeral_requires_shadow",
      "shadow_synced",
    ]),
  })
  .superRefine((probe, ctx) => {
    if (
      probe.durability_state === "persistent_local" &&
      probe.storage_persisted !== true
    ) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["storage_persisted"],
        message:
          "REFUSED_DURABILITY_CONTRADICTION: persistent_local origin claims durable without storage_persisted true",
      });
    }
    if (
      probe.durability_state === "shadow_synced" &&
      probe.shadow_replicated_epoch < 1
    ) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ["shadow_replicated_epoch"],
        message:
          "REFUSED_DURABILITY_CONTRADICTION: shadow_synced claim with shadow_replicated_epoch 0",
      });
    }
  });

/** @readonly */
const DURABLE_WHEN_PREDICATES = Object.freeze({
  /** @param {DurabilityProbe} p */
  persistent_local_persisted: (p) =>
    p.durability_state === "persistent_local" && p.storage_persisted === true,
  /** @param {DurabilityProbe} p */
  shadow_synced: (p) => p.durability_state === "shadow_synced",
});

/**
 * Schema for the authored descriptor
 * (`priv/surfaces/aleph_durability_descriptor.json`). The badge strings are
 * pinned: they are the cross-repo contract with the browser host plane. The
 * object schemas (top level, `fields`, `badge`) are strict (Zod
 * `strictObject`): unknown keys are refused, never silently stripped (R5).
 */
export const durabilityIndicatorDescriptorSchema = z.strictObject({
  descriptorKind: z.literal("ash_surface.projection/durability_indicator"),
  semanticId: z.string().min(1),
  boundary: z.string().min(1),
  sourceContract: z.string().min(1),
  fields: z.strictObject({
    storage_persisted: z.literal("boolean"),
    webkit_itp_risk: z.literal("boolean"),
    shadow_replicated_epoch: z.literal("unsignedLong"),
    durability_state: z
      .array(z.enum(["persistent_local", "ephemeral_requires_shadow", "shadow_synced"]))
      .length(3),
  }),
  badge: z.strictObject({
    unprobed: z.literal("unprobed"),
    durable: z.literal("durable"),
    syncing: z.literal("syncing_shadow"),
    durableWhen: z.array(z.enum(Object.keys(DURABLE_WHEN_PREDICATES))).min(1),
    refusals: z.record(z.string(), z.string()),
  }),
});

/**
 * @param {unknown} descriptor
 * @returns {{descriptorKind: string, semanticId: string, boundary: string,
 *   sourceContract: string, fields: object, badge: {unprobed: string,
 *   durable: string, syncing: string, durableWhen: string[], refusals: object}}}
 */
function parseDescriptor(descriptor) {
  const parsed = durabilityIndicatorDescriptorSchema.safeParse(descriptor);
  if (!parsed.success) {
    throw new DurabilityBadgeError(
      "REFUSED_BAD_DESCRIPTOR",
      "durability indicator descriptor failed its boundary schema",
      parsed.error.issues.map((issue) => ({
        path: issue.path.join("."),
        message: issue.message,
      })),
    );
  }
  return parsed.data;
}

/**
 * Project one durability probe into the badge state, under a validated
 * descriptor.
 *
 * @param {unknown} descriptor authored durability indicator descriptor
 * @param {DurabilityProbe | null} probe null before the first probe
 * @returns {BadgeProjection}
 * @throws {DurabilityBadgeError} REFUSED_BAD_DESCRIPTOR on a descriptor that
 *   fails its schema; REFUSED_DURABILITY_CONTRADICTION on a probe that breaks
 *   the durable-claim laws.
 */
export function durabilityBadge(descriptor, probe) {
  const desc = parseDescriptor(descriptor);

  if (probe === null || probe === undefined) {
    return Object.freeze({
      state: BADGE_STATES[2],
      label: desc.badge.unprobed,
      durable: false,
      durability_state: null,
    });
  }

  const parsed = durabilityProbeSchema.safeParse(probe);
  if (!parsed.success) {
    throw new DurabilityBadgeError(
      "REFUSED_DURABILITY_CONTRADICTION",
      "durability probe failed its boundary schema",
      parsed.error.issues.map((issue) => ({
        path: issue.path.join("."),
        message: issue.message,
      })),
    );
  }

  const state = parsed.data;
  const durable = desc.badge.durableWhen.some((clause) =>
    DURABLE_WHEN_PREDICATES[clause](state),
  );
  const badgeState = durable ? BADGE_STATES[0] : BADGE_STATES[1];

  return Object.freeze({
    state: badgeState,
    label: durable ? desc.badge.durable : desc.badge.syncing,
    durable,
    durability_state: state.durability_state,
  });
}

/**
 * Required cross-origin isolation headers for OPFS persistence (SEM-UI / BL-029).
 * @readonly
 */
export const REQUIRED_OPFS_ISOLATION_HEADERS = Object.freeze({
  coop: "same-origin",
  coep: "require-corp",
});

/**
 * Assert cross-origin isolation (`COOP: same-origin`, `COEP: require-corp`,
 * and `crossOriginIsolated === true`) before enabling OPFS persistence.
 * Fails closed with `REFUSED_OPAQUE_ORIGIN_PERSISTENCE`.
 *
 * @param {object} env
 * @param {boolean} env.crossOriginIsolated
 * @param {string} [env.coop]
 * @param {string} [env.coep]
 * @returns {{crossOriginIsolated: true, coop: "same-origin", coep: "require-corp"}}
 */
export function assertCrossOriginIsolatedForOpfs(env) {
  if (
    !env ||
    env.crossOriginIsolated !== true ||
    env.coop !== REQUIRED_OPFS_ISOLATION_HEADERS.coop ||
    env.coep !== REQUIRED_OPFS_ISOLATION_HEADERS.coep
  ) {
    throw new DurabilityBadgeError(
      "REFUSED_OPAQUE_ORIGIN_PERSISTENCE",
      "OPFS persistence requires crossOriginIsolated === true with COOP: same-origin and COEP: require-corp",
    );
  }
  return Object.freeze({
    crossOriginIsolated: true,
    coop: REQUIRED_OPFS_ISOLATION_HEADERS.coop,
    coep: REQUIRED_OPFS_ISOLATION_HEADERS.coep,
  });
}
