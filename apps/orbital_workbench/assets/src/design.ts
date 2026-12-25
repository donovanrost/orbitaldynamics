// Questions about a spacecraft design that several screens answer, answered once.
import type { Spacecraft } from "./types"

export interface Readiness {
  ready: boolean
  /** Short status for a badge: "Detailed planning ready" or "Detailed planning blocked · 1 of 3 required wheels installed". */
  label: string
  /** Why it's blocked, in a phrase that reads after the design's name; null when ready. */
  reason: string | null
}

/**
 * Can missions plan this design at detailed fidelity? The server decides (it compiles a slew
 * model only from a wheel array spanning all three body axes); this names the reason when it can't.
 */
export function detailedPlanning(craft: Spacecraft | null | undefined): Readiness {
  if (craft?.agility) return { ready: true, label: "Detailed planning ready", reason: null }
  let reason: string
  if (!craft) reason = "design missing"
  else if (!craft.assembly) reason = "not built from parts"
  else {
    const n = craft.compiled?.budgets.wheel_count ?? 0
    reason = n >= 3 ? "its wheel array or inertia is invalid" : `${n} of 3 required wheels installed`
  }
  return { ready: false, label: `Detailed planning blocked · ${reason}`, reason }
}

type Budgets = NonNullable<Spacecraft["compiled"]>["budgets"]

export interface Verdict {
  tone: "gain" | "lost" | "neutral"
  text: string
}

/**
 * What a part change does to detailed planning: clears the blocker, creates one, or moves the
 * wheel count without changing the answer. Null when nothing about it changes.
 */
export function planningVerdict(before: { ready: boolean; wheels: number }, after: { ready?: boolean; wheels: number }): Verdict | null {
  if (after.ready == null) return null
  if (!before.ready && after.ready) return { tone: "gain", text: "Clears planning blocker" }
  if (before.ready && !after.ready) return { tone: "lost", text: `Blocks detailed planning · ${after.wheels} wheels installed` }
  if (!before.ready && after.wheels !== before.wheels) return { tone: "neutral", text: `Still blocked · ${after.wheels} wheels installed` }
  return null
}

export interface Total {
  key: "mass" | "energy" | "solar" | "load"
  label: string
  value: number
  delta: number
  unit: string
  digits: number
  /** Against the design's own limits: over the mass limit, or solar short of the steady load. */
  status: "ok" | "warn" | "bad"
}

/** Resulting totals for a design's budgets, each with its change and its standing against limits. */
export function totals(after: Budgets, before: Budgets): Total[] {
  const limit = after.targets?.mass_kg ?? null
  const short = after.solar_peak_w != null && after.solar_peak_w < after.steady_load_w && after.solar_peak_w > 0
  return [
    { key: "mass", label: "Mass", value: after.mass_kg, delta: after.mass_kg - before.mass_kg, unit: "kg", digits: 2, status: limit != null && after.mass_kg > limit ? "bad" : "ok" },
    { key: "energy", label: "Usable energy", value: after.battery_usable_wh, delta: after.battery_usable_wh - before.battery_usable_wh, unit: "Wh", digits: 0, status: "ok" },
    ...(after.solar_peak_w == null || before.solar_peak_w == null ? [] : [{ key: "solar", label: "Solar peak", value: after.solar_peak_w, delta: after.solar_peak_w - before.solar_peak_w, unit: "W", digits: 0, status: short ? "warn" : "ok" } satisfies Total]),
    { key: "load", label: "Steady load", value: after.steady_load_w, delta: after.steady_load_w - before.steady_load_w, unit: "W", digits: 1, status: short ? "warn" : "ok" },
  ]
}
