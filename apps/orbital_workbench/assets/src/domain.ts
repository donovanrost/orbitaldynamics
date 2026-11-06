// Pure derivations over a run. Everything here reads engine output; nothing invents state.
import type { Activity, Outage, RunDetail, Stage } from "./types"
import { norm, wrap } from "./format"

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

export const planValue = (stage: Stage | undefined) =>
  (stage?.activities ?? []).reduce((v, a) => v + (a.value ?? 0), 0)

const ASSET_TOKENS = ["--a1", "--a2", "--a3", "--a4", "--a5", "--a6"]
export const assetToken = (run: RunDetail | null, id: string) =>
  ASSET_TOKENS[Math.max(0, run?.assets.findIndex((a) => a.id === id) ?? 0) % ASSET_TOKENS.length]
