import { createHash } from "node:crypto";

const WAI_ARIA_SPEC = "https://www.w3.org/TR/wai-aria/";

export const WCAG_22_AA_MIN_TARGET_PX = 24;
export const HOUSE_POINTER_TARGET_FLOOR_PX = 48;

/**
 * @typedef {Object} AccessibilityProbe
 * @property {string} id Stable semantic probe identity.
 * @property {string} role WAI-ARIA role name, e.g. `link`, `button`, `searchbox`.
 * @property {string|RegExp} name Accessible name matched through Playwright getByRole.
 * @property {boolean} [exact=true]
 * @property {number|null} [minTargetPx] Optional per-probe minimum pointer-target size in CSS px.
 */

/**
 * Observe one web surface through Playwright's accessibility semantics.
 *
 * This adapter is OBSERVE-only. It intentionally exposes no click/fill/submit
 * primitive. Consequence-bearing browser work must be constructed separately
 * and admitted by the application's authority/receipt boundary.
 *
 * Playwright is loaded lazily so AshSurface core does not make browser tooling
 * a mandatory runtime dependency. Consumers may inject an already-installed
 * Playwright module through `options.playwright`.
 *
 * @param {string} target URL to observe.
 * @param {Object} [options]
 * @param {Object} [options.playwright] Playwright module; lazily imported when omitted.
 * @param {"chromium"|"firefox"|"webkit"} [options.browser="chromium"]
 * @param {boolean} [options.headless=true]
 * @param {number} [options.timeout=30000]
 * @param {AccessibilityProbe[]} [options.probes=[]]
 * @param {number|null} [options.minTargetPx] Optional minimum pointer-target size in CSS px.
 * @param {"house"|"wcag22_aa"|null} [options.targetFloor] Optional named pointer-target floor (`48` or `24` px).
 * @returns {Promise<Object>} AshSurface ObservationProjection-compatible object.
 */
export async function observeAccessibility(target, options = {}) {
  if (typeof target !== "string" || target.length === 0) {
    throw new TypeError("target must be a non-empty URL string");
  }

  const playwright = options.playwright ?? (await import("playwright"));
  const browserName = options.browser ?? "chromium";
  const browserType = playwright[browserName];

  if (!browserType || typeof browserType.launch !== "function") {
    throw new TypeError(`unsupported Playwright browser: ${browserName}`);
  }

  const probes = options.probes ?? [];
  const browser = await browserType.launch({ headless: options.headless ?? true });
  const context = await browser.newContext();
  const page = await context.newPage();

  try {
    const response = await page.goto(target, {
      waitUntil: "domcontentloaded",
      timeout: options.timeout ?? 30_000,
    });

    const ariaSnapshot = await page.locator("body").ariaSnapshot();
    const probeResults = [];

    for (const probe of probes) {
      assertProbe(probe);

      const locator = page.getByRole(probe.role, {
        name: probe.name,
        exact: probe.exact ?? true,
      });
      const count = await locator.count();
      const first = count > 0 ? locator.first() : null;
      const visible = first ? await first.isVisible() : false;
      const enforcedMinPx =
        probe.minTargetPx ??
        options.minTargetPx ??
        (options.targetFloor === "house"
          ? HOUSE_POINTER_TARGET_FLOOR_PX
          : options.targetFloor === "wcag22_aa"
            ? WCAG_22_AA_MIN_TARGET_PX
            : null);

      const rawBox =
        count === 1 && visible && typeof first.boundingBox === "function"
          ? await first.boundingBox()
          : null;
      const boundingBox = rawBox
        ? Object.freeze({
            x: rawBox.x,
            y: rawBox.y,
            width: rawBox.width,
            height: rawBox.height,
          })
        : null;
      const targetSize = boundingBox
        ? Object.freeze({
            width: boundingBox.width,
            height: boundingBox.height,
            wcag22AaMinPx: WCAG_22_AA_MIN_TARGET_PX,
            houseFloorPx: HOUSE_POINTER_TARGET_FLOOR_PX,
            meetsWcag22Aa:
              boundingBox.width >= WCAG_22_AA_MIN_TARGET_PX &&
              boundingBox.height >= WCAG_22_AA_MIN_TARGET_PX,
            meetsHouseFloor:
              boundingBox.width >= HOUSE_POINTER_TARGET_FLOOR_PX &&
              boundingBox.height >= HOUSE_POINTER_TARGET_FLOOR_PX,
            enforcedMinPx,
            meetsEnforcedFloor:
              enforcedMinPx == null
                ? null
                : boundingBox.width >= enforcedMinPx && boundingBox.height >= enforcedMinPx,
          })
        : null;

      probeResults.push(
        Object.freeze({
          id: probe.id,
          role: probe.role,
          accessibleName: String(probe.name),
          count,
          visible,
          href: first ? await first.getAttribute("href") : null,
          ariaDisabled: first ? await first.getAttribute("aria-disabled") : null,
          boundingBox,
          targetSize,
          standing: probeStanding(count, visible, targetSize, enforcedMinPx),
        }),
      );
    }

    const facts = {
      title: await page.title(),
      httpStatus: response?.status() ?? null,
      accessibility: {
        vocabulary: WAI_ARIA_SPEC,
        snapshot: ariaSnapshot,
        probes: probeResults,
      },
    };

    const exactSubject = page.url();
    const stateDigest = createHash("sha256")
      .update(`${exactSubject}:${JSON.stringify(facts)}`)
      .digest("hex");

    return Object.freeze({
      observationId: `obs_${stateDigest.slice(0, 16)}`,
      exactSubject,
      observedAt: new Date().toISOString(),
      stateDigest,
      facts,
      evidenceRefs: [],
      standing: probeResults.some((probe) => probe.standing !== "ALIVE")
        ? "PARTIAL_ALIVE"
        : "ALIVE",
      projectionPurpose: "accessibility_surface_observation",
      authorityBoundary: "OBSERVE",
    });
  } finally {
    await context.close();
    await browser.close();
  }
}

function assertProbe(probe) {
  if (!probe || typeof probe !== "object") throw new TypeError("probe must be an object");
  if (typeof probe.id !== "string" || probe.id.length === 0) {
    throw new TypeError("probe.id must be a non-empty string");
  }
  if (typeof probe.role !== "string" || probe.role.length === 0) {
    throw new TypeError("probe.role must be a non-empty WAI-ARIA role name");
  }
  if (!(typeof probe.name === "string" || probe.name instanceof RegExp)) {
    throw new TypeError("probe.name must be a string or RegExp accessible name");
  }
}

function probeStanding(count, visible, targetSize, enforcedMinPx) {
  if (count === 0) return "MISSING";
  if (count > 1) return "AMBIGUOUS";
  if (!visible) return "BLOCKED";
  if (enforcedMinPx != null && targetSize && !targetSize.meetsEnforcedFloor) {
    return "BLOCKED";
  }
  return "ALIVE";
}
