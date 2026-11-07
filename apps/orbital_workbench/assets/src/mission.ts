// Editing workbench mission documents. Unsaved edits live in the study's draft (`study:<id>`)
// under keys like "fleet|helios|altitude_km" or "request|r1|parameters|target_radius_km", so
// one Save sends every pending change and the server checks the whole document at once.
import { humanize } from "./format"
import type { FleetGroup, MissionDocument, MissionRequest, MissionTarget } from "./types"

export type ItemKind = "fleet" | "target" | "request"

export const SEP = "|"
export const fieldKey = (...parts: string[]) => parts.join(SEP)

const LIST = { fleet: "fleet", target: "targets", request: "requests" } as const
const NOUN = { fleet: "fleet group", target: "target", request: "request" } as const
/** Fields whose draft text is kept as text rather than parsed as a number. */
const TEXT = new Set(["design_id", "target", "model", "fidelity", "activity_type"])
/** Numbers that may be left blank to fall back to a default. */
const OPTIONAL = new Set(["spacing_deg"])
/** Request windows are edited as seconds after the mission epoch. */
export const RELATIVE = new Set(["starts_at_s", "ends_at_s"])

type Item = FleetGroup | MissionTarget | MissionRequest
type ItemOf = { fleet: FleetGroup; target: MissionTarget; request: MissionRequest }
export const items = (doc: MissionDocument, kind: ItemKind): Item[] => doc[LIST[kind]]
export const findItem = <K extends ItemKind>(doc: MissionDocument | null | undefined, kind: K, id: string): ItemOf[K] | undefined =>
  doc ? (items(doc, kind).find((x) => x.id === id) as ItemOf[K] | undefined) : undefined

export const itemPrefix = (kind: ItemKind, id: string) => `${kind}${SEP}${id}${SEP}`
export const itemDrafted = (drafts: Record<string, string> | undefined, kind: ItemKind, id: string) =>
  Object.keys(drafts ?? {}).some((k) => k.startsWith(itemPrefix(kind, id)))

function parse(field: string, raw: string, before: unknown, what: string): unknown {
  if (TEXT.has(field) || typeof before === "string") return raw.trim()
  if (typeof before === "boolean") return raw.trim() === "true"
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
  for (const [key, raw] of Object.entries(drafts)) {
    const [head, ...rest] = key.split(SEP)
    if (head === "doc") {
      const f = rest[0] as keyof MissionDocument
      ;(doc as unknown as Record<string, unknown>)[f] = parse(f, raw, doc[f], humanize(f))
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
export function newItem(doc: MissionDocument, kind: ItemKind, source?: Item): Item {
  const list = items(doc, kind)
  const from = JSON.parse(JSON.stringify(source ?? list[list.length - 1])) as Item
  from.id = uniqueId(doc, kind, from.id)
  if (kind === "fleet") {
    const g = from as FleetGroup
    g.phase_deg = wrap360((g.phase_deg ?? 0) + 30)
    if (!source) g.count = 1
  } else if (kind === "target") {
    const t = from as MissionTarget
    t.name = t.id
    t.longitude_deg = wrap180(t.longitude_deg + (source ? 1 : 10))
  }
  return from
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
