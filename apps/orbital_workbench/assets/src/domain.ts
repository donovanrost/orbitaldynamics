// Pure derivations over a run. Everything here reads engine output; nothing invents state.
import type { Activity, Analysis, EventType, OrbitEvent, Outage, RunDetail, Stage, UplinkPass, UplinkRequirement } from "./types"
import { fmtT, humanize, norm, wrap } from "./format"

export const EARTH_RADIUS_KM = 6371.0088

export interface StageMeta {
  kind: string
  id: string
  /** Execution cutoff for advance steps; revise steps inherit the previous cutoff. */
  asOf: number | null
  outages: Outage[]
}

export function stageMeta(run: RunDetail, i: number): StageMeta {
  if (i === 0 || !run.steps[i - 1]) return { kind: "baseline", id: "initial_plan", asOf: null, outages: [] }
  const step = run.steps[i - 1]
  let asOf = step.as_of
  for (let j = i - 1; asOf == null && j > 0; j--) asOf = run.steps[j - 1].as_of
  return { kind: step.kind, id: step.id, asOf, outages: step.outages }
}

/** Services from earlier plans that finished before this stage's cutoff and are no longer planned. */
export function executed(run: RunDetail, i: number): Activity[] {
  const meta = stageMeta(run, i)
  const stage = run.stages[i]
  if (meta.asOf == null || !stage) return []
  const open = new Set(stage.requests.map((r) => r.id))
  const latest = new Map<string, Activity>()
  for (let j = 0; j < i; j++) for (const a of run.stages[j].activities) latest.set(a.req, a)
  return [...latest.values()].filter((a) => !open.has(a.req) && a.end <= meta.asOf!)
}

export interface RequestState {
  status: string
  reasons: string[]
  opps: number | null
  act?: Activity
  executed?: boolean
}

export function requestState(run: RunDetail, i: number, id: string): RequestState {
  const stage = run.stages[i]
  if (!stage) return { status: "pending", reasons: [], opps: null }
  const r = stage.requests.find((x) => x.id === id)
  if (r) return { status: r.status, reasons: r.reasons, opps: r.opps, act: stage.activities.find((a) => a.req === id) }
  const done = executed(run, i).find((a) => a.req === id)
  if (done) return { status: "completed", reasons: [], opps: null, act: done, executed: true }
  return { status: "outside_horizon", reasons: [], opps: null }
}

export const allActivities = (run: RunDetail, i: number): (Activity & { done?: boolean })[] => [
  ...executed(run, i).map((a) => ({ ...a, done: true })),
  ...(run.stages[i]?.activities ?? []),
]

/** Scheduled in this stage, or already executed by an earlier one: the plan serves it. */
export const isServed = (s: string) => s === "scheduled" || s === "completed"

export const statusTone = (s: string) =>
  s === "scheduled" ? "ok" : s === "completed" ? "done" : s === "unfulfilled" ? "warn" : "neutral"

export const statusLabel = (s: string) =>
  ({
    scheduled: "Scheduled",
    unfulfilled: "Not scheduled",
    completed: "Completed",
    outside_horizon: "Outside horizon",
    pending: "Pending",
  })[s] ?? s.replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase())

export interface SubPoint {
  lon: number
  lat: number
  sunLon: number
  sunLat: number
}

export function trackAt(run: RunDetail, assetId: string, abs: number): SubPoint | null {
  const p = run.tracks.find((t) => t.id === assetId)?.p
  if (!p?.length) return null
  const at = (q: (typeof p)[number]) => ({ lon: q[1], lat: q[2], sunLon: q[3], sunLat: q[4] })
  if (abs <= p[0][0]) return at(p[0])
  // Binary search keeps long illumination tracks cheap at animation rate.
  let lo = 0
  let hi = p.length - 1
  if (abs >= p[hi][0]) return at(p[hi])
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1
    if (p[mid][0] <= abs) lo = mid
    else hi = mid
  }
  const a = p[lo]
  const b = p[hi]
  const f = (abs - a[0]) / (b[0] - a[0])
  return {
    lon: wrap(a[1] + norm(b[1] - a[1]) * f),
    lat: a[2] + (b[2] - a[2]) * f,
    sunLon: wrap(a[3] + norm(b[3] - a[3]) * f),
    sunLat: a[4] + (b[4] - a[4]) * f,
  }
}

export function stageResources(run: RunDetail, i: number): Stage["resources"] {
  const own = run.stages[i]?.resources ?? []
  return own.length ? own : (run.stages[0]?.resources ?? [])
}

export function batteryAt(run: RunDetail, i: number, assetId: string, abs: number) {
  const r = stageResources(run, i).find((x) => x.asset === assetId)
  if (!r?.p.length) return null
  let value = r.p[0][1]
  for (const [t, v] of r.p) {
    if (t > abs) break
    value = v
  }
  return { value, reserve: r.reserve }
}

/** Earth-central half-angle (deg) of the region that sees a spacecraft above `elevationDeg`. */
export function visibilityAngleDeg(altitudeKm: number, elevationDeg: number) {
  const e = (elevationDeg * Math.PI) / 180
  return ((Math.acos((EARTH_RADIUS_KM / (EARTH_RADIUS_KM + altitudeKm)) * Math.cos(e)) - e) * 180) / Math.PI
}

const EARTH_MU_KM3_S2 = 398600.4418

/** Two-body period of a circular orbit; used to size track trails, not to propagate. */
export const orbitalPeriodS = (altitudeKm: number) =>
  2 * Math.PI * Math.sqrt((EARTH_RADIUS_KM + altitudeKm) ** 3 / EARTH_MU_KM3_S2)

export interface TargetSite {
  site: string
  lat: number
  lon: number
  reqs: string[]
  /** Set for a mission document's target, which can be selected and moved. */
  id?: string
  /** Elevation mask, for ground stations' coverage circles. */
  minElevation?: number
}

export function targetSites(run: RunDetail): TargetSite[] {
  const sites = new Map<string, TargetSite>()
  for (const r of run.requests) {
    const key = `${r.lat},${r.lon}`
    const site = sites.get(key) ?? { site: r.target.replace(/-\d+$/, ""), lat: r.lat, lon: r.lon, reqs: [] }
    site.reqs.push(r.id)
    sites.set(key, site)
  }
  return [...sites.values()]
}

/** Where a run served a target that has since moved, been renamed or been deleted in the mission. */
export interface TargetGhost {
  target: string
  lat: number
  lon: number
  reqs: string[]
  /** The target's current position when it still exists under the same name. */
  to?: TargetSite
}

const samePlace = (a: { lat: number; lon: number }, b: { lat: number; lon: number }) =>
  Math.abs(a.lat - b.lat) < 1e-6 && Math.abs(norm(a.lon - b.lon)) < 1e-6

/** Run target positions that no current mission target matches. Results refer to these. */
export function targetGhosts(run: RunDetail, sites: TargetSite[]): TargetGhost[] {
  const ghosts = new Map<string, TargetGhost>()
  for (const r of run.requests) {
    const now = sites.find((s) => s.id === r.target)
    if (now && samePlace(now, r)) continue
    const key = `${r.target}@${r.lat},${r.lon}`
    const g = ghosts.get(key) ?? { target: r.target, lat: r.lat, lon: r.lon, reqs: [], to: now }
    g.reqs.push(r.id)
    ghosts.set(key, g)
  }
  return [...ghosts.values()]
}

export const planValue = (stage: Stage | undefined) =>
  (stage?.activities ?? []).reduce((v, a) => v + (a.value ?? 0), 0)

const ASSET_TOKENS = ["--a1", "--a2", "--a3", "--a4", "--a5", "--a6"]
export const assetToken = (run: RunDetail | null, id: string) =>
  ASSET_TOKENS[Math.max(0, run?.assets.findIndex((a) => a.id === id) ?? 0) % ASSET_TOKENS.length]

// ---------- events ----------

const EVENT_COLORS: Record<string, string> = {
  shadow: "--ev-shadow",
  night: "--ev-night",
  orbit: "--ev-orbit",
  comm: "--ev-comm",
  geometry: "--ev-geo",
  operations: "--ev-ops",
}
/** Theme token for an event type's palette name; unknown names fall back to a neutral. */
export const eventToken = (t: Pick<EventType, "color">) => EVENT_COLORS[t.color] ?? "--fg3"

interface EventIndex {
  byType: Map<string, OrbitEvent[]>
  byAsset: Map<string, OrbitEvent[]>
}
const eventIndexCache = new WeakMap<RunDetail, EventIndex>()

/** Events grouped by type and by spacecraft, each sorted by start; built once per run. */
export function eventIndex(run: RunDetail): EventIndex {
  const cached = eventIndexCache.get(run)
  if (cached) return cached
  const byType = new Map<string, OrbitEvent[]>()
  const byAsset = new Map<string, OrbitEvent[]>()
  for (const e of [...(run.events ?? [])].sort((a, b) => a.start - b.start)) {
    byType.set(e.type, [...(byType.get(e.type) ?? []), e])
    if (e.asset) byAsset.set(e.asset, [...(byAsset.get(e.asset) ?? []), e])
  }
  const index = { byType, byAsset }
  eventIndexCache.set(run, index)
  return index
}

export const eventType = (run: RunDetail, id: string) => run.event_types?.find((t) => t.id === id)

/**
 * Orbit boundaries for one spacecraft from whichever event type declares the orbit-counter role
 * (northbound equator crossings for Earth orbits). Orbit 1 starts at the run epoch.
 */
export function orbitStarts(run: RunDetail, asset: string): number[] | null {
  const counter = run.event_types?.find((t) => t.roles?.orbit_counter)
  if (!counter) return null
  const marks = (eventIndex(run).byType.get(counter.id) ?? [])
    .filter((e) => e.asset === asset && e.direction === counter.roles!.orbit_counter)
    .map((e) => e.start)
  return [run.epoch_s, ...marks.filter((t) => t > run.epoch_s + 1)]
}

/** Where the timeline places a type: its catalog hint, else instants as markers, environment intervals as conditions. */
export const eventDisplay = (t: EventType & { display?: string }): "condition" | "lane" | "marker" =>
  t.display === "condition" || t.display === "lane" || t.display === "marker"
    ? t.display
    : t.shape === "instant"
      ? "marker"
      : t.category === "environment"
        ? "condition"
        : "lane"

/** Directions that point "up" get an upward marker; anything else points down. */
export const risingDirection = (d: string | null) =>
  !!d && ["northbound", "ascending", "increasing", "rising", "entry", "aos", "start"].includes(d)

// ---------- why a request was not served ----------

export interface Blocker {
  id: string
  actual: number | boolean | null
  limit: number | boolean | null
  unit: string | null
  comparison: string | null
  margin: number | null
}

/** The checks one spacecraft failed for one request at the sample nearest time `abs`. */
export function blockersAt(a: Analysis, abs: number): { t: number; blockers: Blocker[] } | null {
  if (!a.s.length || !a.checks) return null
  let best = a.s[0]
  for (const s of a.s) if (Math.abs(s[0] - abs) < Math.abs(best[0] - abs)) best = s
  return { t: best[0], blockers: toBlockers(a, best) }
}

/** Failed checks of one sample: ids from its bitmask, actual values when the sample kept them. */
function toBlockers(a: Analysis, s: Analysis["s"][number]): Blocker[] {
  const mask = s[4] ?? 0
  const actuals = new Map((s[5] ?? []).map(([i, v]) => [i, v]))
  const out: Blocker[] = []
  ;(a.checks ?? []).forEach((spec, i) => {
    if (!(mask & (1 << i))) return
    const actual = actuals.has(i) ? actuals.get(i)! : undefined
    const limit = spec.limit
    // Margin is how far past the limit the actual was, in the check's own units.
    const margin =
      typeof actual === "number" && typeof limit === "number" ? (spec.comparison?.includes("max") ? limit - actual : actual - limit) : null
    out.push({ id: spec.id, actual: actual ?? null, limit, unit: spec.unit, comparison: spec.comparison, margin })
  })
  return out
}

/** How far a sample is from passing: fewer failed checks first, then the smallest relative shortfall. */
function missScore(blockers: Blocker[]) {
  const shortfall = blockers.reduce((sum, b) => {
    const scale = typeof b.limit === "number" && b.limit !== 0 ? Math.abs(b.limit) : 1
    return sum + (typeof b.margin === "number" ? Math.abs(b.margin) / scale : 1)
  }, 0)
  return blockers.length * 1e6 + shortfall
}

export type NearestMiss =
  | { kind: "feasible"; asset: string; t: number }
  | { kind: "miss"; asset: string; t: number; blockers: Blocker[] }
  | { kind: "unknown" }

/**
 * For a request, the sample (across every spacecraft) that came closest to passing: the fewest
 * failed checks, then the smallest shortfall. Works for any request model, since it reads the
 * model's own checks. "feasible" means some sample passed everything and scheduling, not geometry,
 * left the request out.
 */
export function nearestMiss(run: RunDetail, stageIndex: number, req: string): NearestMiss {
  const analyses = (run.stages[stageIndex]?.analyses ?? []).filter((a) => a.req === req && a.checks)
  let best: { asset: string; t: number; blockers: Blocker[]; score: number } | null = null
  for (const a of analyses)
    for (const s of a.s) {
      if (s[1]) return { kind: "feasible", asset: a.asset, t: s[0] }
      const blockers = toBlockers(a, s)
      const score = missScore(blockers)
      if (!best || score < best.score) best = { asset: a.asset, t: s[0], blockers, score }
    }
  return best ? { kind: "miss", asset: best.asset, t: best.t, blockers: best.blockers } : { kind: "unknown" }
}

// ---------- uplinks ----------

export interface UplinkView {
  req: UplinkRequirement
  /** For a served request: the first pass after booking that could carry its command. */
  carrying: UplinkPass | null
  /** For a served request: the last pass that still could, so booking must come before its start. */
  bookBy: UplinkPass | null
}

/**
 * Passes that could carry `req`'s command to `asset` under direct routing: allocated, to that
 * spacecraft, long enough, ending by the deadline and starting after the booking. With crosslinks
 * this would follow relay paths instead.
 */
export function uplinkPasses(run: RunDetail, req: UplinkRequirement, asset: string, ignoreBooking = false): UplinkPass[] {
  return (run.commanding?.passes ?? []).filter(
    (p) =>
      p.status === "allocated" &&
      p.asset === asset &&
      p.end - p.start >= req.minimum_contact_s &&
      p.end <= req.deadline_s &&
      (ignoreBooking || req.booked_at_s == null || p.start >= req.booked_at_s),
  )
}

/** How a request's command reaches its spacecraft in the run, or null when it didn't need one. */
export function uplinkView(run: RunDetail, reqId: string, act?: Activity): UplinkView | null {
  const req = run.commanding?.requirements.find((r) => r.request_id === reqId)
  if (!req) return null
  if (!act) return { req, carrying: null, bookBy: null }
  const before = (p: UplinkPass) => p.end + req.lead_time_s <= act.start
  const carrying = uplinkPasses(run, req, act.asset).find(before) ?? null
  const usable = uplinkPasses(run, req, act.asset, true).filter(before)
  return { req, carrying, bookBy: usable[usable.length - 1] ?? null }
}

// ---------- why a request was or wasn't served ----------

/**
 * The library decides each spacecraft in three gates, in order: physical opportunities (geometry
 * and lighting), availability (declared outages clip them), then command delivery. A gate only
 * runs on what the previous one left, so a spacecraft's final status names the first gate that
 * emptied it, and later gates were never checked.
 */
export type Gate = "clear" | "blocked" | "unchecked"

export interface SpacecraftDecision {
  asset: string
  physical: Gate
  available: Gate
  command: Gate
  /** The first gate that blocked it, in words; null when every gate is clear. */
  why: string | null
  outage?: Outage
  /** The outage's span in mission time, e.g. "T+06:20–T+08:50". */
  outageSpan?: string
}

const PHYSICALLY_OK = new Set(["opportunities_found", "no_available_opportunity", "no_command_delivery_opportunity"])

export function spacecraftDecisions(run: RunDetail, stageIndex: number, req: string): SpacecraftDecision[] {
  const r = run.requests.find((x) => x.id === req)
  const outages = stageMeta(run, stageIndex).outages
  const rel = (t: number) => fmtT(t - run.epoch_s)
  return (run.stages[stageIndex]?.analyses ?? [])
    .filter((a) => a.req === req)
    .map((a) => {
      if (!PHYSICALLY_OK.has(a.status))
        return { asset: a.asset, physical: "blocked", available: "unchecked", command: "unchecked", why: a.ok ? `${humanize(a.status)}.` : "No sampled instant passed every geometry and lighting check." }
      const outage = r && outages.find((o) => o.asset === a.asset && o.start < r.end && o.end > r.start)
      if (a.status === "no_available_opportunity") {
        const outageSpan = outage ? `${rel(outage.start)}–${rel(outage.end)}` : undefined
        return {
          asset: a.asset, physical: "clear", available: "blocked", command: "unchecked", outage, outageSpan,
          why: outage ? `${humanize(outage.id)} outage, ${outageSpan}, covers every time geometry allowed.` : "Unavailable at every time geometry allowed.",
        }
      }
      if (a.status === "no_command_delivery_opportunity" || a.cmd?.reason === "no_eligible_command_contact")
        return { asset: a.asset, physical: "clear", available: "clear", command: "blocked", why: "No contact could deliver its command before the last feasible start." }
      return { asset: a.asset, physical: "clear", available: "clear", command: "clear", why: null }
    })
}

/** One sentence that leads the decision: the specific blocker when the run records one. */
export function decisionLead(ds: SpacecraftDecision[]): string | null {
  if (!ds.length) return null
  const names = (xs: SpacecraftDecision[]) => listJoin(xs.map((d) => d.asset))
  const clear = ds.filter((d) => !d.why)
  if (clear.length) return `${names(clear)} could serve it, so the scheduler left it out rather than a constraint.`
  const feasible = ds.filter((d) => d.physical === "clear")
  if (!feasible.length) return "No spacecraft met the geometry and lighting checks during the window."
  const parts: string[] = []
  for (const d of feasible.filter((d) => d.outage)) parts.push(`${d.asset} was in the ${humanize(d.outage!.id).toLowerCase()} outage (${d.outageSpan})`)
  const off = feasible.filter((d) => d.available === "blocked" && !d.outage)
  if (off.length) parts.push(`${names(off)} ${off.length === 1 ? "was" : "were"} unavailable`)
  const cmd = feasible.filter((d) => d.command === "blocked")
  if (cmd.length) parts.push(`${names(cmd)} couldn't receive ${cmd.length === 1 ? "its" : "their"} command in time`)
  const clauses = parts.length < 2 ? parts[0] : `${parts.slice(0, -1).join(", ")}, and ${parts[parts.length - 1]}`
  return `Geometry and lighting allowed it, but ${clauses}.`
}

const listJoin = (xs: string[]) => (xs.length < 2 ? xs.join("") : `${xs.slice(0, -1).join(", ")} and ${xs[xs.length - 1]}`)
