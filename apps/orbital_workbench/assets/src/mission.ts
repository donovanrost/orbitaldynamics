// Editing workbench mission documents. Unsaved edits live in the study's draft (`study:<id>`)
// under keys like "fleet|helios|altitude_km" or "request|r1|parameters|site_service|region|radius_km", so
// one Save sends every pending change and the server checks the whole document at once.
import { humanize } from "./format"
import type { Commanding, FleetGroup, GroundSite, MissionDocument, MissionRequest, MissionStation, MissionTarget } from "./types"

export type ItemKind = "fleet" | "target" | "request" | "station"

export const SEP = "|"
export const fieldKey = (...parts: string[]) => parts.join(SEP)

const LIST = { fleet: "fleet", target: "targets", request: "requests", station: "stations" } as const
export const NOUN = { fleet: "fleet group", target: "target", request: "request", station: "ground station" } as const
/** Fields whose draft text is kept as text rather than parsed as a number. */
const TEXT = new Set(["design_id", "target", "model", "fidelity", "activity_type"])
/** Numbers that may be left blank to fall back to a default. */
const OPTIONAL = new Set(["spacing_deg", "booked_at_s", "initial_wh", "max_depth_of_discharge", "maneuver_w", "payload_w"])
/** On/off fields that may be absent from the saved document. */
const BOOLEAN = new Set(["needs_uplink", "uplink"])
/** Request times are edited as seconds after the mission epoch. */
export const RELATIVE = new Set(["starts_at_s", "ends_at_s", "booked_at_s"])

/** Commanding settings for a mission that turns uplinks on. Examples, not anyone's requirement. */
export const COMMANDING_DEFAULTS: Commanding = { routing: "direct", lead_time_s: 300, minimum_contact_s: 60 }
/** Draft key that turns commanding on ("on") or off ("off"). */
export const COMMANDING_KEY = fieldKey("doc", "commanding")

type Item = FleetGroup | MissionTarget | MissionRequest | MissionStation
type ItemOf = { fleet: FleetGroup; target: MissionTarget; request: MissionRequest; station: MissionStation }
/** The document's list of `kind`; stations are optional, so their list is created on first use. */
export const items = (doc: MissionDocument, kind: ItemKind): Item[] => (kind === "station" ? (doc.stations ??= []) : doc[LIST[kind]])
export const findItem = <K extends ItemKind>(doc: MissionDocument | null | undefined, kind: K, id: string): ItemOf[K] | undefined =>
  doc ? (items(doc, kind).find((x) => x.id === id) as ItemOf[K] | undefined) : undefined

export const itemPrefix = (kind: ItemKind, id: string) => `${kind}${SEP}${id}${SEP}`
export const itemDrafted = (drafts: Record<string, string> | undefined, kind: ItemKind, id: string) =>
  Object.keys(drafts ?? {}).some((k) => k.startsWith(itemPrefix(kind, id)))

function parse(field: string, raw: string, before: unknown, what: string): unknown {
  if (field === "initial_momentum_nms") {
    if (!raw.trim()) return null
    const values = raw.trim().split(/[\s,]+/).map(Number)
    if (values.length < 3 || !values.every(Number.isFinite)) throw new Error("Initial momentum needs one value per wheel.")
    return values
  }
  if (TEXT.has(field) || typeof before === "string") return raw.trim()
  if (typeof before === "boolean" || BOOLEAN.has(field)) return raw.trim() === "true"
  if (raw.trim() === "" && OPTIONAL.has(field)) return null
  const n = Number(raw)
  if (raw.trim() === "" || !Number.isFinite(n)) throw new Error(`${what} needs a number.`)
  return n
}

export interface Applied {
  doc: MissionDocument
  /** [kind, old id, new id] for every renamed item. */
  renames: [ItemKind, string, string][]
}

/** The document with every pending edit applied. Throws an Error with a readable message. */
export function applyDrafts(saved: MissionDocument, drafts: Record<string, string> = {}): Applied {
  const doc: MissionDocument = JSON.parse(JSON.stringify(saved))
  const renames: Applied["renames"] = []
  // Turning commanding on or off goes first, so its settings' edits have somewhere to land.
  if (drafts[COMMANDING_KEY] === "off") doc.commanding = null
  if (drafts[COMMANDING_KEY] === "on") doc.commanding ??= { ...COMMANDING_DEFAULTS }
  for (const [key, raw] of Object.entries(drafts)) {
    if (key === COMMANDING_KEY) continue
    const [head, ...rest] = key.split(SEP)
    if (head === "doc") {
      // "doc|duration_s" or a nested setting like "doc|commanding|lead_time_s".
      let obj = doc as unknown as Record<string, unknown>
      for (const p of rest.slice(0, -1)) {
        if (obj[p] == null) obj = {}
        else obj = obj[p] as Record<string, unknown>
      }
      const f = rest[rest.length - 1]
      obj[f] = parse(f, raw, obj[f], humanize(f))
      continue
    }
    if (!(head in LIST)) continue
    const kind = head as ItemKind
    const [id, ...path] = rest
    const item = items(doc, kind).find((x) => x.id === id) as unknown as Record<string, unknown> | undefined
    if (!item || !path.length) continue
    if (path[0] === "id") {
      const next = raw.trim()
      if (!next) throw new Error(`The ${NOUN[kind]} ${id} needs a name.`)
      if (next.includes(SEP)) throw new Error(`Names can't contain "${SEP}".`)
      if (next !== id) renames.push([kind, id, next])
      continue
    }
    let obj = item
    for (const p of path.slice(0, -1)) obj = (obj[p] ??= {}) as Record<string, unknown>
    const f = path[path.length - 1]
    const value = parse(f, raw, obj[f], `${humanize(f)} on ${NOUN[kind]} ${id}`)
    obj[f] = RELATIVE.has(f) && typeof value === "number" ? doc.epoch_s + value : value
  }
  // Renames go last so every other edit could still find its item by the old name.
  for (const [kind, from, to] of renames) {
    const item = items(doc, kind).find((x) => x.id === from)!
    item.id = to
    if (kind === "station") (item as MissionStation).name = to
    if (kind === "target") {
      ;(item as MissionTarget).name = to
      doc.requests.forEach((r) => r.target === from && (r.target = to))
    }
  }
  return { doc, renames }
}

// ---------- new items ----------

/** Every name a new item could collide with, including the spacecraft a group expands into. */
function taken(doc: MissionDocument, kind: ItemKind): Set<string> {
  if (kind !== "fleet") return new Set(items(doc, kind).map((x) => x.id))
  return new Set(doc.fleet.flatMap((g) => [g.id, ...Array.from({ length: g.count }, (_, n) => `${g.id}-${n + 1}`)]))
}

export function uniqueId(doc: MissionDocument, kind: ItemKind, base: string) {
  const used = taken(doc, kind)
  const stem = base.replace(/-\d+$/, "") || kind
  if (!used.has(base)) return base
  for (let n = 2; ; n++) if (!used.has(`${stem}-${n}`)) return `${stem}-${n}`
}

const wrap360 = (deg: number) => ((deg % 360) + 360) % 360
const wrap180 = (deg: number) => ((((deg + 180) % 360) + 360) % 360) - 180

/** A copy of `source` (or the last item) under a fresh name, nudged so the two are distinguishable. */
/** The first station of a mission that has none: a high-latitude site that sees every polar orbit. */
const FIRST_STATION: MissionStation = { id: "station", name: "station", latitude_deg: 78.23, longitude_deg: 15.39, altitude_km: 0.5, minimum_elevation_deg: 5 }

export function newItem(doc: MissionDocument, kind: ItemKind, source?: Item): Item {
  const list = items(doc, kind)
  const from = JSON.parse(JSON.stringify(source ?? list[list.length - 1] ?? FIRST_STATION)) as Item
  from.id = uniqueId(doc, kind, from.id)
  if (kind === "fleet") {
    const g = from as FleetGroup
    g.phase_deg = wrap360((g.phase_deg ?? 0) + 30)
    if (!source) g.count = 1
  } else if (kind === "target" || kind === "station") {
    const t = from as MissionTarget
    t.name = t.id
    if (list.length) t.longitude_deg = wrap180(t.longitude_deg + (source ? 1 : 10))
  }
  return from
}

/**
 * Whether commands can be uplinked from a catalog site: true if any band is documented as
 * uplink, false if every band is documented as receive-only, null when unknown. (The server's
 * `GroundSites.uplink?/1` says the same.)
 */
export function siteUplink(site: GroundSite): boolean | null {
  if (site.bands.some((b) => b.uplink === true)) return true
  if (site.bands.length && site.bands.every((b) => b.uplink === false)) return false
  return null
}

const slug = (s: string) =>
  s
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "") || "station"

/**
 * A mission station copied from a catalog site, named like "ksat-svalbard" or "aws-oregon-1".
 * Five degrees is a common commercial elevation mask.
 */
export function stationFromSite(doc: MissionDocument, site: GroundSite): MissionStation {
  const id = uniqueId(doc, "station", slug(`${site.provider.split(" ")[0]} ${site.name.split(/[(,]/)[0]}`))
  return {
    id,
    name: id,
    latitude_deg: site.latitude_deg,
    longitude_deg: site.longitude_deg,
    altitude_km: site.altitude_m == null ? 0 : +(site.altitude_m / 1000).toFixed(4),
    minimum_elevation_deg: 5,
    site_id: site.id,
    uplink: siteUplink(site),
  }
}

/** A request at `targetId` covering the whole horizon, modelled on the mission's last request. */
export function newRequest(doc: MissionDocument, targetId: string): MissionRequest {
  const r = newItem(doc, "request") as MissionRequest
  return {
    ...r,
    id: uniqueId(doc, "request", `${targetId}-request`),
    target: targetId,
    starts_at_s: doc.epoch_s,
    ends_at_s: doc.epoch_s + doc.duration_s,
  }
}

/** Why `id` can't be deleted, or null when it can. */
export function cannotDelete(doc: MissionDocument, kind: ItemKind, id: string): string | null {
  if (kind === "fleet" && doc.fleet.length === 1) return "A mission needs at least one fleet group."
  if (kind === "request" && doc.requests.length === 1) return "A mission needs at least one request."
  if (kind === "station") return null
  if (kind === "target") {
    const n = doc.requests.filter((r) => r.target === id).length
    if (n) return `${id} is used by ${n === 1 ? "a request" : `${n} requests`}. Retarget or delete ${n === 1 ? "it" : "them"} first.`
    if (doc.targets.length === 1) return "A mission needs at least one target."
  }
  return null
}

/** Spacecraft ids a fleet group expands into, as the compiler names them. */
export const groupAssets = (g: FleetGroup) => (g.count === 1 ? [g.id] : Array.from({ length: g.count }, (_, n) => `${g.id}-${n + 1}`))

export const assetCount = (doc: MissionDocument) => doc.fleet.reduce((n, g) => n + (g.count || 1), 0)

/** "Maximum target sun elevation" and "°" from "maximum_target_sun_elevation_deg". */
export function paramLabel(key: string): { label: string; unit: string } {
  const units: [RegExp, string][] = [
    [/_deg_s$/, "°/s"],
    [/_deg$/, "°"],
    [/_w_m2$/, "W/m²"],
    [/_km$/, "km"],
    [/_wh$/, "Wh"],
    [/_s$/, "s"],
  ]
  const hit = units.find(([re]) => re.test(key))
  return { label: humanize(hit ? key.replace(hit[0], "") : key), unit: hit?.[1] ?? "" }
}

// ---------- bulk generation ----------

export interface GenerateSpec {
  targets:
    | { mode: "existing"; ids: string[] }
    | { mode: "grid"; lat: [number, number]; lon: [number, number]; spacing: number; minElevation: number }
  windows: { mode: "horizon" } | { mode: "repeat"; every: number; length: number; offset: number }
  duration: number
  value: number
  /** Request whose model, parameters and costs the new requests copy. */
  template: string
  replace: boolean
  /** Each request is booked this many seconds before its window opens; null means before the mission starts. */
  bookedBefore: number | null
}

export const MAX_REQUESTS = 100
export const MAX_GRID_TARGETS = 100

const hemi = (v: number, pos: string, neg: string) => `${+Math.abs(v).toFixed(2)}${v >= 0 ? pos : neg}`
const unique = (base: string, used: Set<string>) => {
  let id = base
  for (let n = 2; used.has(id); n++) id = `${base}-${n}`
  used.add(id)
  return id
}

/** Grid points from `a` to `b` inclusive, `step` apart (a float-safe count, not repeated addition). */
function steps(a: number, b: number, step: number): number[] {
  const [lo, hi] = a <= b ? [a, b] : [b, a]
  if (!(step > 0)) return [lo]
  const n = Math.floor((hi - lo) / step + 1e-9)
  return Array.from({ length: n + 1 }, (_, i) => +(lo + i * step).toFixed(6))
}

/** Service windows as [start, end] epoch seconds, each long enough for the service. */
export function windows(doc: MissionDocument, spec: GenerateSpec): [number, number][] {
  const end = doc.epoch_s + doc.duration_s
  const w = spec.windows
  if (w.mode === "horizon") return spec.duration <= doc.duration_s ? [[doc.epoch_s, end]] : []
  if (!(w.every > 0) || !(w.length > 0)) return []
  const out: [number, number][] = []
  for (let s = doc.epoch_s + Math.max(0, w.offset); s + spec.duration <= end && out.length <= MAX_REQUESTS; s += w.every) {
    const e = Math.min(s + w.length, end)
    if (e - s >= spec.duration) out.push([s, e])
  }
  return out
}

export function gridTargets(spec: GenerateSpec): { lat: number; lon: number }[] {
  const t = spec.targets
  if (t.mode !== "grid") return []
  const lats = steps(Math.max(-89, t.lat[0]), Math.min(89, t.lat[1]), t.spacing)
  const lons = steps(t.lon[0], t.lon[1], t.spacing)
  return lats.flatMap((lat) => lons.map((lon) => ({ lat, lon: wrap180(lon) })))
}

/** New targets and requests for `spec`; nothing in `doc` is changed. */
export function generate(doc: MissionDocument, spec: GenerateSpec): { targets: MissionTarget[]; requests: MissionRequest[] } {
  const template = doc.requests.find((r) => r.id === spec.template) ?? doc.requests[0]
  const usedTargets = new Set(doc.targets.map((t) => t.id))
  const usedRequests = new Set(spec.replace ? [] : doc.requests.map((r) => r.id))
  const t = spec.targets
  const targets: MissionTarget[] =
    t.mode === "grid"
      ? gridTargets(spec).map(({ lat, lon }) => {
          const id = unique(`grid-${hemi(lat, "N", "S")}-${hemi(lon, "E", "W")}`, usedTargets)
          return { id, name: id, latitude_deg: lat, longitude_deg: lon, altitude_km: 0, minimum_elevation_deg: t.minElevation }
        })
      : []
  const at = t.mode === "grid" ? targets.map((x) => x.id) : t.ids
  const spans = windows(doc, spec)
  const requests = at.flatMap((target) =>
    spans.map(([start, end], i) => ({
      ...JSON.parse(JSON.stringify(template)),
      id: unique(spans.length === 1 ? `${target}-request` : `${target}-${i + 1}`, usedRequests),
      target,
      starts_at_s: start,
      ends_at_s: end,
      duration_s: spec.duration,
      value: spec.value,
      booked_at_s: spec.bookedBefore == null ? null : start - spec.bookedBefore,
    })),
  )
  return { targets, requests }
}

// ---------- what changed since a run ----------

const SETTINGS: [keyof MissionDocument, string][] = [
  ["epoch_s", "Epoch"],
  ["duration_s", "Horizon"],
  ["sample_step_s", "Sample interval"],
  ["asset_separation_s", "Time between services"],
  ["fidelity", "Planning fidelity"],
  ["commanding", "Commanding"],
  ["exclusion_regions", "Exclusion regions"],
]
const LISTS: [ItemKind, string][] = [["fleet", "Fleet groups"], ["target", "Targets"], ["station", "Ground stations"], ["request", "Requests"]]
const same = (a: unknown, b: unknown) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null)

/**
 * The differences between a run's captured document and the mission now, as short phrases:
 * "Horizon", "Requests: 2 changed, 1 added". Empty when the authored inputs match.
 */
export function documentChanges(before: MissionDocument, after: MissionDocument): string[] {
  const out: string[] = SETTINGS.filter(([k]) => !same(before[k], after[k])).map(([, label]) => label)
  for (const [kind, noun] of LISTS) {
    const was = new Map(items(before, kind).map((x) => [x.id, x]))
    const now = new Map(items(after, kind).map((x) => [x.id, x]))
    const added = [...now.keys()].filter((id) => !was.has(id)).length
    const removed = [...was.keys()].filter((id) => !now.has(id)).length
    const changed = [...now].filter(([id, x]) => was.has(id) && !same(was.get(id), x)).length
    const parts = [changed && `${changed} changed`, added && `${added} added`, removed && `${removed} removed`].filter(Boolean)
    if (parts.length) out.push(`${noun}: ${parts.join(", ")}`)
  }
  return out
}

/**
 * A station's uplink standing as planning will treat it. Unknown counts as able, so it's
 * labelled as an assumption wherever the station appears.
 */
export function stationUplink(st: Pick<MissionStation, "uplink">): { short: string; label: string; tone: "ok" | "warn" | "neutral" } {
  if (st.uplink === true) return { short: "uplink", label: "Can uplink", tone: "ok" }
  if (st.uplink === false) return { short: "receive only", label: "Receive only", tone: "neutral" }
  return { short: "uplink assumed", label: "Uplink assumed (not documented)", tone: "warn" }
}
