// Event wording shared by the timeline popover, the map and the Events table. Everything is
// derived from the catalog entry, so new event types get sensible text without code here.
import type { EventType, OrbitEvent, RunDetail } from "./types"
import { fmtNum, fmtT, humanize } from "./format"

const LIMIT_WORDS: Record<string, string> = {
  cylindrical_shadow: "cylindrical shadow",
  no_penumbra_model: "no penumbra",
  interpolated_state_source: "interpolated states",
  geocentric_spherical_coordinates: "geocentric spherical Earth",
  declared_in_study_inputs: "declared in study inputs",
  not_derived_from_geometry: "not derived from geometry",
  spherical_earth: "spherical Earth",
  campaign_environment: "study sun & Earth rotation",
  no_refraction: "no refraction",
}

/** Short source and limits line, e.g. "Computed · cylindrical shadow, no penumbra". */
export function describeLimits(t: EventType): string {
  // The source already says where a declared event came from; repeating it adds nothing.
  const picked = t.limits.filter((l) => !["search_policy_limited", "analysis_only", "declared_in_study_inputs"].includes(l)).slice(0, 3)
  const words = picked.map((l) => LIMIT_WORDS[l] ?? l.replace(/_/g, " "))
  return `${t.source === "computed" ? "Computed by the engine" : "Declared in the study"}${words.length ? ` · ${words.join(", ")}` : ""}`
}

export function describeEvent(run: RunDetail, t: EventType, e: OrbitEvent) {
  const rel = (abs: number) => fmtT(abs - run.epoch_s)
  const subject = [e.asset, e.station, e.target].filter(Boolean).join(" · ")
  const time = e.end != null ? `${rel(e.start)} – ${rel(e.end)} · ${fmtNum(e.end - e.start)} s` : `at ${rel(e.start)}`
  const extra: string[] = []
  if (e.direction) extra.push(humanize(e.direction))
  const reqs = e.attrs.requests
  if (Array.isArray(reqs) && reqs.length) extra.push(`for ${reqs.join(", ")}`)
  if (typeof e.attrs.id === "string") extra.push(e.attrs.id)
  if (e.attrs.clipped) extra.push("cut off by the run's start or end")
  return {
    title: t.label,
    lines: [[subject, time].filter(Boolean).join(" · "), extra.join(" · "), describeLimits(t)].filter(Boolean),
  }
}
