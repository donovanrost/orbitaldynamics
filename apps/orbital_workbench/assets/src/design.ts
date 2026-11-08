// Questions about a spacecraft design that several screens answer, answered once.
import type { Spacecraft } from "./types"

export interface Readiness {
  ready: boolean
  /** Short status for a badge: "Detailed planning ready" or "Detailed planning blocked · 1 of 3 wheels installed". */
  label: string
  /** Why it's blocked, in a phrase that reads after the design's name; null when ready. */
  reason: string | null
}

/**
 * Can missions plan this design at detailed fidelity? The server decides (it compiles a slew
 * model only from a working set of three reaction wheels); this names the reason when it can't.
 */
export function detailedPlanning(craft: Spacecraft | null | undefined): Readiness {
  if (craft?.agility) return { ready: true, label: "Detailed planning ready", reason: null }
  let reason: string
  if (!craft) reason = "design missing"
  else if (!craft.assembly) reason = "not built from parts"
  else {
    const n = craft.compiled?.budgets.wheel_count ?? 0
    reason = n === 3 ? "its three wheels don't form a working set" : `${n} of 3 wheels installed`
  }
  return { ready: false, label: `Detailed planning blocked · ${reason}`, reason }
}
