import type { EventType, OrbitEvent, RunDetail, Selection, Stage, UplinkPass } from "../types"
import { clamp, fmtClock } from "../format"
import { assetToken, eventDisplay, eventIndex, eventToken, executed, orbitStarts, requestState, risingDirection, stageMeta, stageResources, batteryAt, uplinkView } from "../domain"
import { alpha, C, mono, ui } from "./canvas"

export const GUTTER = 128
/** Height of the time-axis header (ticks, then the orbit ruler), where dragging pans the view. */
export const AXIS_H = 38
const RULER_Y = 22
const RIGHT_PAD = 16

/** Visible span of the run, in seconds from its epoch. */
export interface TimeWindow {
  start: number
  end: number
}

/** Shared time axis for the timeline and battery charts, so they line up. */
export class TimeAxis {
  w = 1
  constructor(
    public run: RunDetail,
    public view: TimeWindow,
  ) {}
  get span() {
    return Math.max(1e-6, this.view.end - this.view.start)
  }
  get px() {
    return Math.max(1, this.w - GUTTER - RIGHT_PAD)
  }
  x = (abs: number) => GUTTER + ((abs - this.run.epoch_s - this.view.start) / this.span) * this.px
  t = (x: number) => clamp(this.view.start + ((x - GUTTER) / this.px) * this.span, 0, this.run.duration_s)
  /** Seconds represented by one pixel. */
  get secondsPerPx() {
    return this.span / this.px
  }

  drawTicks(g: CanvasRenderingContext2D, top: number, bottom: number) {
    g.font = mono(10)
    g.textBaseline = "middle"
    const steps = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 21600, 43200, 86400]
    const step = steps.find((s) => (s / this.span) * this.px >= 70) ?? 86400
    for (let s = Math.ceil(this.view.start / step) * step; s <= this.view.end; s += step) {
      const x = Math.round(this.x(this.run.epoch_s + s)) + 0.5
      g.strokeStyle = C["--line-soft"]
      g.beginPath()
      g.moveTo(x, top - 4)
      g.lineTo(x, bottom)
      g.stroke()
      g.fillStyle = C["--fg3"]
      g.fillText(fmtClock(s), x + 4, 12)
    }
  }

  /** Restricts drawing to the plot area so zoomed-out items never spill into the row headers. */
  clipPlot(g: CanvasRenderingContext2D, h: number) {
    g.save()
    g.beginPath()
    g.rect(GUTTER, 0, this.w - GUTTER, h)
    g.clip()
  }

  drawPlayhead(g: CanvasRenderingContext2D, t: number, top: number, bottom: number) {
    const px = Math.round(this.x(this.run.epoch_s + t)) + 0.5
    g.strokeStyle = C["--fg"]
    g.lineWidth = 1
    g.beginPath()
    g.moveTo(px, top - 6)
    g.lineTo(px, bottom)
    g.stroke()
    g.fillStyle = C["--fg"]
    g.beginPath()
    g.moveTo(px - 5, top - 10)
    g.lineTo(px + 5, top - 10)
    g.lineTo(px, top - 4)
    g.fill()
    return px
  }
}

/** Something drawn on the timeline that the popover can describe. Times are absolute. */
export type TimelineItem =
  | { kind: "service"; asset: string; req: string; start: number; end: number; done: boolean }
  | { kind: "opportunity"; asset: string; req: string; start: number; end: number; used: boolean }
  | { kind: "density"; row: RowKind; subject: string; start: number; end: number; count: number; total: number; lanes: number }
  | { kind: "outage"; asset: string; id: string; start: number; end: number; scope: string[] }
  | { kind: "window"; ids: string[]; start: number; end: number }
  | { kind: "row"; row: RowKind; id: string; collapsible: boolean }
  | { kind: "event"; event: OrbitEvent; type: EventType; request?: string }
  | { kind: "orbit"; asset: string; n: number; start: number; end: number }

interface HitRect {
  x0: number
  x1: number
  y0: number
  y1: number
  z: number
  item: TimelineItem
}

/** Items narrower than this stay drawable and hoverable when zoomed out. */
const MIN_BAR_PX = 3
const MIN_HIT_PX = 8

// ---------- row layout ----------
//
// A spacecraft row stacks lanes of opportunity windows, packed so that no two overlapping windows
// share a lane. Each service is drawn inside the window it fills; a service with no window in this
// stage (executed earlier) takes a slot of its own. Later strips (eclipse, contacts) append below
// the lanes without changing how they are laid out.

const ROW_PAD = 6
const LANE_H = 10
const LANE_GAP = 4
const DENSITY_H = 10
/**
 * Experimental encodings, switchable from the timeline toolbar while we settle on one.
 * service: how a scheduled service is coloured; window: how an opportunity window is drawn.
 */
export interface TimelineStyle {
  service: "sun" | "asset" | "asset-edge" | "neutral"
  window: "fill" | "outline" | "faint"
}
export const DEFAULT_STYLE: TimelineStyle = { service: "sun", window: "fill" }

/** Rows with more lanes than this collapse to a density bar until expanded. */
export const MAX_LANES = 4
const REQUEST_ROW_H = 28
const MIN_ROW_H = 26
/** Space under the rows for the legend. */
export const LEGEND_H = 24

type Opp = Stage["opps"][number]
export interface Service {
  asset: string
  req: string
  start: number
  end: number
  done: boolean
}
/** One packed item: an opportunity window with the services inside it, or a service on its own. */
export interface Slot {
  start: number
  end: number
  opp: Opp | null
  services: Service[]
}

/** Timeline rows are either spacecraft or requests; both use the same lanes. */
export type RowKind = "asset" | "request"
export type RowMode = { mode: "assets" | "requests"; sort: "status" | "window" | "id" }

export interface RowLayout {
  kind: RowKind
  id: string
  /** Request rows: the request's allowed window, drawn faintly behind the row. */
  window: { start: number; end: number } | null
  y: number
  h: number
  /** Packed lanes; empty when the row is collapsed. */
  lanes: { y: number; slots: Slot[] }[]
  density: { y: number; slots: Slot[] } | null
  laneCount: number
  /** Condition intervals (e.g. eclipse), tinted behind the whole row. */
  conditions: OrbitEvent[]
  /** Interval events sharing one events lane, packed so overlaps stack. */
  eventLanes: { y: number; events: OrbitEvent[] }[]
  /** Instants, drawn on the row's baseline. */
  markers: OrbitEvent[]
  markerY: number
}

const EVENT_LANE_H = 6
const MARK_H = 8

const SPACECRAFT_SUBJECTS = ["asset", "asset_station"]
const TARGET_SUBJECTS = ["target", "asset_target"]

/**
 * A row's shown events, split by how the catalog says to place them. Spacecraft rows take events
 * about the spacecraft (and its stations); request rows take events about the request's target,
 * limited to ones that name the request when the event lists its requests.
 */
function eventsFor(run: RunDetail, row: { kind: RowKind; id: string }, hidden: Record<string, boolean>) {
  const subjects = row.kind === "asset" ? SPACECRAFT_SUBJECTS : TARGET_SUBJECTS
  const types = new Map(
    (run.event_types ?? []).filter((t) => !hidden[t.id] && t.status === "complete" && subjects.includes(t.subject)).map((t) => [t.id, t]),
  )
  let own: OrbitEvent[]
  if (row.kind === "asset") own = eventIndex(run).byAsset.get(row.id) ?? []
  else {
    const target = run.requests.find((r) => r.id === row.id)?.target
    own = (run.events ?? []).filter((e) => {
      const reqs = e.attrs.requests
      return e.target != null && e.target === target && (!Array.isArray(reqs) || reqs.includes(row.id))
    })
  }
  own = own.filter((e) => types.has(e.type))
  const by = (d: string) => own.filter((e) => eventDisplay(types.get(e.type)!) === d)
  return { conditions: by("condition"), lane: by("lane"), markers: by("marker") }
}

const STATUS_ORDER: Record<string, number> = { unfulfilled: 0, scheduled: 1, completed: 2 }

export interface TimelineLayout {
  requestRow: { y: number; h: number }
  rows: RowLayout[]
  height: number
}

/** Greedy interval partitioning: each slot takes the first lane whose last slot has ended. */
export function packLanes<T extends { start: number; end: number }>(items: T[]): T[][] {
  const lanes: { end: number; items: T[] }[] = []
  for (const o of [...items].sort((a, b) => a.start - b.start || a.end - b.end)) {
    const lane = lanes.find((l) => l.end <= o.start)
    if (lane) {
      lane.items.push(o)
      lane.end = o.end
    } else lanes.push({ end: o.end, items: [o] })
  }
  return lanes.map((l) => l.items)
}

/** Groups a spacecraft's services into the windows that contain them. */
function slotsFor(opps: Opp[], services: Service[]): Slot[] {
  const slots: Slot[] = opps.map((o) => ({ start: o.start, end: o.end, opp: o, services: [] }))
  for (const sv of services) {
    const home = slots.find((sl) => sl.opp!.req === sv.req && sv.start >= sl.start - 1e-6 && sv.end <= sl.end + 1e-6)
    if (home) home.services.push(sv)
    else slots.push({ start: sv.start, end: sv.end, opp: null, services: [sv] })
  }
  return slots
}

const layoutCache = new WeakMap<Stage, { key: string; layout: TimelineLayout }>()

export function layoutTimeline(
  run: RunDetail,
  stageIndex: number,
  expanded: Record<string, boolean>,
  hidden: Record<string, boolean> = {},
  rows: RowMode = { mode: "assets", sort: "status" },
): TimelineLayout {
  const stage = run.stages[stageIndex]
  const on = (m: Record<string, boolean>) => Object.keys(m).filter((k) => m[k]).sort().join(",")
  const key = `${run.id}:${rows.mode}:${rows.sort}:${on(expanded)}:${on(hidden)}`
  const cached = stage && layoutCache.get(stage)
  if (cached && cached.key === key) return cached.layout

  const services: Service[] = [
    ...executed(run, stageIndex).map((a) => ({ ...a, done: true })),
    ...(stage?.activities ?? []).map((a) => ({ ...a, done: false })),
  ]
  const opps = stage?.opps ?? []
  // The "Requests" summary band only makes sense above spacecraft rows.
  const requestRow = { y: AXIS_H + 8, h: rows.mode === "assets" ? REQUEST_ROW_H : 0 }
  let y = requestRow.y + requestRow.h

  const subjects =
    rows.mode === "assets"
      ? run.assets.map((a) => ({ kind: "asset" as const, id: a.id, window: null, opps: opps.filter((o) => o.asset === a.id), services: services.filter((sv) => sv.asset === a.id) }))
      : [...run.requests]
          .sort((a, b) => {
            if (rows.sort === "id") return a.id.localeCompare(b.id)
            const status = (id: string) => STATUS_ORDER[requestState(run, stageIndex, id).status] ?? 3
            return (rows.sort === "status" ? status(a.id) - status(b.id) : 0) || a.start - b.start || a.id.localeCompare(b.id)
          })
          .map((r) => ({ kind: "request" as const, id: r.id, window: { start: r.start, end: r.end }, opps: opps.filter((o) => o.req === r.id), services: services.filter((sv) => sv.req === r.id) }))

  const laid: RowLayout[] = subjects.map((sub) => {
    const slots = slotsFor(sub.opps, sub.services)
    const packed = packLanes(slots)
    const expandKey = sub.kind === "asset" ? sub.id : `req:${sub.id}`
    const collapsed = packed.length > MAX_LANES && !expanded[expandKey]
    let inner = y + ROW_PAD
    const lanes = collapsed ? [] : packed.map((laneSlots) => ({ y: (inner += LANE_H + LANE_GAP) - LANE_H - LANE_GAP, slots: laneSlots }))
    const density = collapsed ? { y: inner, slots } : null
    if (density) inner += DENSITY_H + LANE_GAP
    if (!lanes.length && !density) inner = Math.max(inner, y + MIN_ROW_H - ROW_PAD + LANE_GAP)
    const ev = eventsFor(run, sub, hidden)
    const eventLanes = packLanes(ev.lane.map((e) => ({ ...e, end: e.end ?? e.start }))).map((events) => {
      const lane = { y: inner, events }
      inner += EVENT_LANE_H + LANE_GAP
      return lane
    })
    const markerY = inner
    if (ev.markers.length) inner += MARK_H + LANE_GAP
    const h = Math.max(MIN_ROW_H, inner - LANE_GAP + ROW_PAD - y)
    const row = { kind: sub.kind, id: sub.id, window: sub.window, y, h, lanes, density, laneCount: packed.length, conditions: ev.conditions, eventLanes, markers: ev.markers, markerY }
    y += h
    return row
  })
  const layout = { requestRow, rows: laid, height: y + LEGEND_H }
  if (stage) layoutCache.set(stage, { key, layout })
  return layout
}

export class Timeline {
  axis: TimeAxis | null = null
  private hits: HitRect[] = []
  private types = new Map<string, EventType>()
  private carry: { pass: UplinkPass; serviceStart: number } | null = null

  draw(
    g: CanvasRenderingContext2D,
    w: number,
    h: number,
    run: RunDetail,
    stageIndex: number,
    t: number,
    sel: Selection,
    view: TimeWindow,
    expanded: Record<string, boolean>,
    style: TimelineStyle = DEFAULT_STYLE,
    hidden: Record<string, boolean> = {},
    rowMode: RowMode = { mode: "assets", sort: "status" },
  ) {
    const axis = (this.axis = new TimeAxis(run, view))
    axis.w = w
    this.hits = []
    g.fillStyle = C["--panel"]
    g.fillRect(0, 0, w, h)
    const stage = run.stages[stageIndex]
    if (!stage) return
    const layout = layoutTimeline(run, stageIndex, expanded, hidden, rowMode)
    this.types = new Map((run.event_types ?? []).map((t) => [t.id, t]))
    const meta = stageMeta(run, stageIndex)
    const done = executed(run, stageIndex)
    const top = AXIS_H
    const bottom = Math.min(h, layout.height) - LEGEND_H
    const selReq = sel.kind === "request" ? sel.id : null
    // The pass carrying the selected request's command, outlined in its spacecraft's event lane.
    const selAct = selReq ? stage.activities.find((a) => a.req === selReq) : undefined
    const carrying = selReq && selAct ? uplinkView(run, selReq, selAct)?.carrying : null
    this.carry = carrying && selAct ? { pass: carrying, serviceStart: selAct.start } : null
    // Times outside the view (plus a margin) are skipped, so long runs draw only what is visible.
    const lo = run.epoch_s + view.start - axis.span * 0.02
    const hi = run.epoch_s + view.end + axis.span * 0.02
    const visible = (a: { start: number; end: number }) => a.end >= lo && a.start <= hi

    // Row headers and separators, outside the plot clip.
    const statusColor = (st: string) => (st === "scheduled" ? C["--ok"] : st === "unfulfilled" ? C["--warn"] : st === "completed" ? C["--sun"] : C["--fg3"])
    const header = (label: string, y: number, rh: number, row?: { kind: RowKind; id: string }, collapsible = false, open = false) => {
      if (rh <= 0) return
      g.strokeStyle = C["--line-soft"]
      g.beginPath()
      g.moveTo(0, y + rh + 0.5)
      g.lineTo(w, y + rh + 0.5)
      g.stroke()
      const cy = y + Math.min(rh, MIN_ROW_H) / 2 + (row ? 1 : 0)
      const selected = !!row && sel.kind === (row.kind === "asset" ? "asset" : "request") && "id" in sel && sel.id === row.id
      if (selected) {
        g.fillStyle = alpha(C["--focus"], 0.08)
        g.fillRect(0, y + 1, w, rh - 1)
      }
      if (row?.kind === "asset") {
        g.fillStyle = C[assetToken(run, row.id) as keyof typeof C]
        g.fillRect(16, cy - 4, 8, 8)
      } else if (row) {
        // Request rows lead with their status in this stage.
        g.fillStyle = statusColor(requestState(run, stageIndex, row.id).status)
        g.beginPath()
        g.arc(20, cy, 3.5, 0, 7)
        g.fill()
      }
      g.fillStyle = selected ? C["--fg"] : C["--fg2"]
      g.font = ui(11.5, selected ? 600 : 400)
      g.textBaseline = "middle"
      let text = label
      while (text.length > 4 && g.measureText(text).width > GUTTER - (collapsible ? 48 : 36)) text = text.slice(0, -2) + "…"
      g.fillText(text, row ? 30 : 16, cy)
      if (collapsible) {
        // Disclosure for rows that can collapse to a density bar.
        g.fillStyle = C["--fg3"]
        g.font = mono(10)
        g.textAlign = "right"
        g.fillText(open ? "▾" : "▸", GUTTER - 10, cy)
        g.textAlign = "left"
      }
    }
    header("Requests", layout.requestRow.y, layout.requestRow.h)
    for (const row of layout.rows) {
      const collapsible = row.laneCount > MAX_LANES
      const expandKey = row.kind === "asset" ? row.id : `req:${row.id}`
      header(row.id, row.y, row.h, row, collapsible, !!expanded[expandKey])
      this.hits.push({ x0: 0, x1: GUTTER, y0: row.y, y1: row.y + row.h, z: 0, item: { kind: "row", row: row.kind, id: row.id, collapsible } })
    }

    // Orbit ruler: numbered from the run's orbit-counter events, for the selected spacecraft.
    const rulerAsset = sel.kind === "asset" ? sel.id : run.assets.find((a) => (orbitStarts(run, a.id)?.length ?? 0) > 1)?.id
    const starts = rulerAsset ? orbitStarts(run, rulerAsset) : null
    if (starts) {
      g.font = ui(9.5)
      g.fillStyle = C["--fg3"]
      g.textBaseline = "middle"
      g.textAlign = "right"
      g.fillText(`orbits · ${rulerAsset}`, GUTTER - 8, RULER_Y + 7)
      g.textAlign = "left"
    }

    axis.clipPlot(g, h)
    axis.drawTicks(g, top, bottom)
    if (starts && rulerAsset) this.drawRuler(g, axis, run, rulerAsset, starts)
    // The selected service's interval on the ruler, readable even when its row is scrolled away.
    const selService = selReq ? selAct ?? done.find((a) => a.req === selReq) : undefined
    if (selService) this.markInterval(g, axis, selService.start, selService.end)

    if (meta.asOf != null) {
      const x = axis.x(meta.asOf)
      g.fillStyle = alpha(C["--fg3"], 0.11)
      g.fillRect(GUTTER, top, x - GUTTER, bottom - top)
      g.strokeStyle = C["--fg3"]
      g.setLineDash([3, 3])
      g.beginPath()
      g.moveTo(x + 0.5, top)
      g.lineTo(x + 0.5, bottom)
      g.stroke()
      g.setLineDash([])
    }

    // Request windows: requests sharing a window are one band.
    if (layout.requestRow.h > 0) {
      const cy = layout.requestRow.y + layout.requestRow.h / 2
      const groups = new Map<string, { start: number; end: number; ids: string[] }>()
      for (const r of run.requests) {
        const key = `${r.start}-${r.end}`
        const gr = groups.get(key) ?? { start: r.start, end: r.end, ids: [] }
        gr.ids.push(r.id)
        groups.set(key, gr)
      }
      const list = [...groups.values()]
      list.forEach((gr, k) => {
        if (!visible(gr)) return
        // Overlapping windows alternate between two half-height bands so each stays visible.
        const overlaps = list.some((o, j) => j !== k && o.start < gr.end && gr.start < o.end)
        const half = overlaps ? (k % 2 ? 1 : -1) : 0
        const y0 = half ? cy + (half < 0 ? -8 : 1) : cy - 7
        const hh = half ? 7 : 14
        const [x0, x1] = this.span(axis, gr.start, gr.end)
        const on = !!selReq && gr.ids.includes(selReq)
        g.fillStyle = on ? alpha(C["--focus"], 0.35) : C["--line"]
        g.fillRect(x0, y0, x1 - x0, hh)
        this.hit(x0, x1, y0, y0 + hh, 1, { kind: "window", ids: gr.ids, start: gr.start, end: gr.end })
      })
    }

    for (const row of layout.rows) {
      const col = C[assetToken(run, row.id) as keyof typeof C]
      if (row.window && visible(row.window)) {
        const [a, b] = this.span(axis, row.window.start, row.window.end)
        g.fillStyle = alpha(C["--fg3"], 0.08)
        g.fillRect(a, row.y + 1, b - a, row.h - 1)
      }
      this.drawConditions(g, axis, row, lo, hi)
      for (const o of meta.outages.filter((o) => row.kind === "asset" && o.asset === row.id && visible(o))) {
        const [x0, x1] = this.span(axis, o.start, o.end)
        const y0 = row.y + 2
        const y1 = row.y + row.h - 2
        g.save()
        g.beginPath()
        g.rect(x0, y0, x1 - x0, y1 - y0)
        g.clip()
        g.strokeStyle = alpha(C["--bad"], 0.35)
        for (let k = x0 - row.h; k < x1; k += 6) {
          g.beginPath()
          g.moveTo(k, y1)
          g.lineTo(k + row.h, y0)
          g.stroke()
        }
        g.restore()
        g.strokeStyle = C["--bad"]
        g.strokeRect(x0 + 0.5, y0 + 0.5, x1 - x0 - 1, y1 - y0 - 1)
        this.hit(x0, x1, y0, y1, 1, { kind: "outage", asset: o.asset, id: o.id, start: o.start, end: o.end, scope: o.scope })
      }

      // Request rows mix spacecraft, so each window takes its own spacecraft's colour; selecting a
      // request highlights its row there rather than dimming every other row.
      const slotColour = (slot: Slot) => (row.kind === "asset" ? col : C[assetToken(run, slot.opp?.asset ?? slot.services[0]?.asset ?? "") as keyof typeof C])
      const dims = row.kind === "asset" && !!selReq
      for (const lane of row.lanes)
        for (const slot of lane.slots) {
          if (!visible(slot)) continue
          const sc = slotColour(slot)
          if (slot.opp) {
            const o = slot.opp
            const isUsed = slot.services.length > 0
            // Trim 1 px at each end so windows that touch still read as separate.
            let [x0, x1] = this.span(axis, o.start, o.end)
            if (x1 - x0 > 4) [x0, x1] = [x0 + 1, x1 - 1]
            const on = dims && o.req === selReq
            this.window(g, x0, x1, lane.y, sc, style, dims ? (on ? 1 : 0.2) : isUsed ? 1 : 0.6)
            if (on) {
              g.strokeStyle = C["--focus"]
              g.lineWidth = 1.5
              g.strokeRect(x0 - 1, lane.y - 1, x1 - x0 + 2, LANE_H + 2)
              g.lineWidth = 1
            }
            this.hit(x0, x1, lane.y, lane.y + LANE_H, 2, { kind: "opportunity", asset: o.asset, req: o.req, start: o.start, end: o.end, used: isUsed })
          }
          for (const sv of slot.services) this.bar(g, axis, sv, lane.y - 1, LANE_H + 2, dims ? selReq : null, sc, style)
        }

      if (row.density) {
        this.drawDensity(g, axis, row, row.kind === "asset" ? col : C["--fg2"], visible, dims ? selReq : null)
        for (const slot of row.density.slots)
          for (const sv of slot.services) if (visible(sv)) this.bar(g, axis, sv, row.density.y - 1, DENSITY_H + 2, dims ? selReq : null, slotColour(slot), style)
      }

      this.drawEventLanes(g, axis, row, lo, hi)
      this.drawMarkers(g, axis, row, lo, hi)
    }

    axis.drawPlayhead(g, t, top, bottom)
    g.restore()

    let lx = GUTTER
    const ly = bottom + LEGEND_H / 2
    g.font = mono(10)
    g.textBaseline = "middle"
    const legend = (mark: (x: number, y: number) => void, label: string) => {
      mark(lx, ly)
      g.fillStyle = C["--fg3"]
      g.fillText(label, lx + 16, ly)
      lx += 28 + g.measureText(label).width
    }
    const sample = C["--fg2"]
    legend((x, y) => this.window(g, x, x + 11, y - 5, sample, style, 1), "opportunity window")
    legend((x, y) => (this.window(g, x - 4, x + 15, y - 5, sample, style, 1), this.serviceFill(g, x + 1, x + 9, y - 6, LANE_H + 2, sample, style, false)), "service in its window")
    if (done.length) legend((x, y) => ((g.fillStyle = C["--fg3"]), g.fillRect(x, y - 6, 11, LANE_H + 2)), "executed")
    if (meta.outages.length) legend((x, y) => ((g.strokeStyle = C["--bad"]), g.strokeRect(x + 0.5, y - 4.5, 11, 9)), "outage")
    // Event types come from the catalog; a type with nothing in this run says so.
    for (const type of run.event_types ?? []) {
      if (hidden[type.id] || type.status !== "complete") continue
      const col = this.eventColor(type)
      const display = eventDisplay(type)
      const label = type.count ? type.label.toLowerCase() : `${type.label.toLowerCase()} · none`
      legend((x, y) => {
        g.fillStyle = type.count ? col : alpha(col, 0.35)
        if (display === "marker") (g.beginPath(), g.moveTo(x + 5.5, y - 4), g.lineTo(x + 10, y + 4), g.lineTo(x + 1, y + 4), g.closePath(), g.fill())
        else if (display === "condition") ((g.fillStyle = alpha(col, type.count ? 0.25 : 0.12)), g.fillRect(x, y - 5, 11, 10), (g.fillStyle = col), g.fillRect(x, y - 5, 11, 2))
        else g.fillRect(x, y - 3, 11, EVENT_LANE_H)
      }, label)
    }
  }

  private eventColor(type: EventType) {
    return C[eventToken(type) as keyof typeof C] ?? C["--fg3"]
  }

  /** Conditions shade the full row behind its lanes, with a bar along the top edge. */
  private drawConditions(g: CanvasRenderingContext2D, axis: TimeAxis, row: RowLayout, lo: number, hi: number) {
    for (const e of row.conditions) {
      if ((e.end ?? e.start) < lo || e.start > hi) continue
      const type = this.types.get(e.type)!
      const col = this.eventColor(type)
      const [a, b] = this.span(axis, e.start, e.end ?? e.start)
      g.fillStyle = alpha(col, 0.13)
      g.fillRect(a, row.y + 1, b - a, row.h - 1)
      g.fillStyle = alpha(col, 0.8)
      g.fillRect(a, row.y + 1, b - a, 2)
      this.hit(a, b, row.y, row.y + row.h, 0.4, { kind: "event", event: e, type })
    }
  }

  private drawEventLanes(g: CanvasRenderingContext2D, axis: TimeAxis, row: RowLayout, lo: number, hi: number) {
    for (const lane of row.eventLanes)
      for (const e of lane.events) {
        if ((e.end ?? e.start) < lo || e.start > hi) continue
        const type = this.types.get(e.type)!
        const [a, b] = this.span(axis, e.start, e.end ?? e.start)
        g.fillStyle = alpha(this.eventColor(type), 0.9)
        g.fillRect(a, lane.y, b - a, EVENT_LANE_H)
        const c = this.carry
        if (c && row.kind === "asset" && row.id === c.pass.asset && e.type === "station_contact" && e.station === c.pass.station && Math.abs(e.start - c.pass.start) < 1) {
          // Outline the pass, then a dashed lead from its end to the service it commands.
          g.save()
          g.strokeStyle = C["--sun"]
          g.lineWidth = 1.5
          g.strokeRect(a - 1, lane.y - 1, b - a + 2, EVENT_LANE_H + 2)
          const xs = axis.x(c.serviceStart)
          if (xs > b) {
            g.setLineDash([3, 3])
            g.beginPath()
            g.moveTo(b + 1, lane.y + EVENT_LANE_H / 2)
            g.lineTo(xs, lane.y + EVENT_LANE_H / 2)
            g.stroke()
          }
          g.restore()
        }
        this.hit(a, b, lane.y - 2, lane.y + EVENT_LANE_H + 2, 2.5, { kind: "event", event: e, type, request: row.kind === "request" ? row.id : undefined })
      }
  }

  /** Instants on the row's baseline: direction markers, or plain ticks when too dense to tell apart. */
  private drawMarkers(g: CanvasRenderingContext2D, axis: TimeAxis, row: RowLayout, lo: number, hi: number) {
    const shown = row.markers.filter((e) => e.start >= lo && e.start <= hi)
    const xs = shown.map((e) => axis.x(e.start))
    const dense = xs.some((x, i) => i > 0 && x - xs[i - 1] < 6)
    const y = row.markerY
    shown.forEach((e, i) => {
      const type = this.types.get(e.type)!
      const col = this.eventColor(type)
      const x = xs[i]
      if (dense) {
        g.fillStyle = alpha(col, 0.6)
        return g.fillRect(Math.round(x), y + 1, 1, MARK_H - 2)
      }
      g.fillStyle = col
      g.beginPath()
      if (e.direction == null) g.rect(x - 1, y, 2, MARK_H)
      else if (risingDirection(e.direction)) (g.moveTo(x, y), g.lineTo(x + 4, y + MARK_H), g.lineTo(x - 4, y + MARK_H))
      else (g.moveTo(x, y + MARK_H), g.lineTo(x + 4, y), g.lineTo(x - 4, y))
      g.closePath()
      g.fill()
      this.hit(x - 5, x + 5, y - 2, y + MARK_H + 2, 2.6, { kind: "event", event: e, type })
    })
  }

  /** Orbit numbers between orbit-counter events, drawn under the tick labels. */
  private drawRuler(g: CanvasRenderingContext2D, axis: TimeAxis, run: RunDetail, asset: string, starts: number[]) {
    const end = run.epoch_s + run.duration_s
    g.font = mono(9.5)
    g.textBaseline = "middle"
    starts.forEach((s0, i) => {
      const s1 = starts[i + 1] ?? end
      const xa = axis.x(s0)
      const xb = axis.x(s1)
      if (xb < GUTTER || xa > axis.w) return
      g.fillStyle = alpha(C["--fg3"], i % 2 ? 0.1 : 0.18)
      g.fillRect(xa, RULER_Y, xb - xa, 14)
      if (i > 0) {
        g.fillStyle = C["--fg3"]
        g.fillRect(Math.round(xa), RULER_Y, 1, 14)
      }
      const width = Math.min(xb, axis.w) - Math.max(xa, GUTTER)
      const label = width > 64 ? `orbit ${i + 1}` : width > 16 ? `${i + 1}` : ""
      if (label) {
        g.fillStyle = C["--fg2"]
        g.textAlign = "center"
        g.fillText(label, (Math.max(xa, GUTTER) + Math.min(xb, axis.w)) / 2, RULER_Y + 7)
        g.textAlign = "left"
      }
      this.hits.push({ x0: Math.max(xa, GUTTER), x1: xb, y0: RULER_Y, y1: RULER_Y + 14, z: 1, item: { kind: "orbit", asset, n: i + 1, start: s0, end: s1 } })
    })
  }

  /** Collapsed rows: shade by how many windows overlap at each moment. */
  private drawDensity(g: CanvasRenderingContext2D, axis: TimeAxis, row: RowLayout, col: string, visible: (a: { start: number; end: number }) => boolean, selReq: string | null) {
    const d = row.density!
    const opps = d.slots.flatMap((sl) => (sl.opp ? [sl.opp] : []))
    const edges = [...new Set(opps.flatMap((o) => [o.start, o.end]))].sort((a, b) => a - b)
    const max = row.laneCount
    for (let i = 0; i < edges.length - 1; i++) {
      const seg = { start: edges[i], end: edges[i + 1] }
      if (!visible(seg)) continue
      const count = opps.filter((o) => o.start < seg.end && o.end > seg.start).length
      if (!count) continue
      const [x0, x1] = this.span(axis, seg.start, seg.end)
      const hasSel = !!selReq && opps.some((o) => o.req === selReq && o.start < seg.end && o.end > seg.start)
      g.fillStyle = hasSel ? alpha(C["--focus"], 0.6) : alpha(col, 0.18 + 0.72 * (count / max))
      g.fillRect(x0, d.y, x1 - x0, DENSITY_H)
      this.hit(x0, x1, d.y - 1, d.y + DENSITY_H + 1, 2, { kind: "density", row: row.kind, subject: row.id, start: seg.start, end: seg.end, count, total: opps.length, lanes: row.laneCount })
    }
  }

  /** Screen extent of a time span, widened to stay visible when it is shorter than a few pixels. */
  private span(axis: TimeAxis, start: number, end: number): [number, number] {
    const x0 = axis.x(start)
    const x1 = axis.x(end)
    if (x1 - x0 >= MIN_BAR_PX) return [x0, x1]
    const mid = (x0 + x1) / 2
    return [mid - MIN_BAR_PX / 2, mid + MIN_BAR_PX / 2]
  }

  private hit(x0: number, x1: number, y0: number, y1: number, z: number, item: TimelineItem) {
    if (x1 - x0 < MIN_HIT_PX) {
      const mid = (x0 + x1) / 2
      ;[x0, x1] = [mid - MIN_HIT_PX / 2, mid + MIN_HIT_PX / 2]
    }
    this.hits.push({ x0, x1, y0, y1, z, item })
  }

  /** An opportunity window in the chosen style; `weight` scales it down when dimmed or unused. */
  private window(g: CanvasRenderingContext2D, x0: number, x1: number, y: number, col: string, style: TimelineStyle, weight: number) {
    if (style.window === "outline") {
      g.strokeStyle = alpha(col, 0.75 * weight)
      g.strokeRect(x0 + 0.5, y + 0.5, x1 - x0 - 1, LANE_H - 1)
    } else {
      g.fillStyle = alpha(col, (style.window === "faint" ? 0.22 : 0.5) * weight)
      g.fillRect(x0, y, x1 - x0, LANE_H)
    }
  }

  private serviceFill(g: CanvasRenderingContext2D, x0: number, x1: number, y: number, h: number, col: string, style: TimelineStyle, done: boolean) {
    const fill = done ? C["--fg3"] : style.service === "sun" ? C["--sun"] : style.service === "neutral" ? C["--fg"] : col
    g.fillStyle = fill
    g.fillRect(x0, y, x1 - x0, h)
    if (style.service === "asset-edge" && !done) {
      // A panel-coloured edge separates a service from a window of the same hue.
      g.strokeStyle = C["--panel"]
      g.lineWidth = 1.5
      g.strokeRect(x0 + 0.75, y + 0.75, x1 - x0 - 1.5, h - 1.5)
      g.lineWidth = 1
    }
  }

  /** A service, drawn a pixel taller than its window on each side so it reads as the part used. */
  private bar(g: CanvasRenderingContext2D, axis: TimeAxis, a: Service, y: number, h: number, selReq: string | null, col: string, style: TimelineStyle) {
    const [x0, x1] = this.span(axis, a.start, a.end)
    this.serviceFill(g, x0, x1, y, h, col, style, a.done)
    if (a.req === selReq) {
      g.strokeStyle = C["--focus"]
      g.lineWidth = 2
      g.strokeRect(x0 - 1.5, y - 1.5, x1 - x0 + 3, h + 3)
      g.lineWidth = 1
    }
    this.hit(x0, x1, y, y + h, 3, { kind: "service", asset: a.asset, req: a.req, start: a.start, end: a.end, done: a.done })
  }

  private markInterval(g: CanvasRenderingContext2D, axis: TimeAxis, start: number, end: number) {
    const x0 = axis.x(start)
    const x1 = Math.max(x0 + 2, axis.x(end))
    g.fillStyle = alpha(C["--focus"], 0.14)
    g.fillRect(x0, 0, x1 - x0, AXIS_H)
    g.fillStyle = C["--focus"]
    g.fillRect(Math.round(x0), 0, 1.5, AXIS_H)
    g.fillRect(Math.round(x1) - 1, 0, 1.5, AXIS_H)
    const rel = (abs: number) => fmtClock(abs - axis.run.epoch_s)
    const label = `${rel(start)}–${rel(end)}`
    g.font = mono(10)
    const tw = g.measureText(label).width
    const lx = Math.min(Math.max(GUTTER + 2, (x0 + x1) / 2 - tw / 2), axis.w - tw - 4)
    g.fillStyle = C["--panel"]
    g.fillRect(lx - 3, 4, tw + 6, 15)
    g.fillStyle = C["--focus"]
    g.textBaseline = "middle"
    g.fillText(label, lx, 12)
  }

  /** The topmost item under a point: services over opportunities over windows; narrower wins ties. */
  itemAt(x: number, y: number): TimelineItem | null {
    let best: HitRect | null = null
    for (const r of this.hits) {
      if (x < r.x0 || x > r.x1 || y < r.y0 || y > r.y1) continue
      if (!best || r.z > best.z || (r.z === best.z && r.x1 - r.x0 < best.x1 - best.x0)) best = r
    }
    return best?.item ?? null
  }
}

export function drawBattery(g: CanvasRenderingContext2D, w: number, h: number, run: RunDetail, stageIndex: number, t: number, sel: Selection, view: TimeWindow): TimeAxis {
  const axis = new TimeAxis(run, view)
  axis.w = w
  g.fillStyle = C["--panel"]
  g.fillRect(0, 0, w, h)
  const res = stageResources(run, stageIndex)
  if (!res.length) return axis
  const values = res.flatMap((r) => r.p.map((p) => p[1])).concat(res.flatMap((r) => (r.reserve == null ? [] : [r.reserve])))
  const lo = Math.floor(Math.min(...values)) - 0.5
  const hi = Math.ceil(Math.max(...values)) + 0.5
  const top = AXIS_H
  const bottom = h - 20
  const y = (v: number) => bottom - ((v - lo) / (hi - lo)) * (bottom - top)
  const vstep = Math.max(1, Math.ceil((hi - lo) / 6))
  g.font = mono(10)
  g.textBaseline = "middle"
  for (let v = Math.ceil(lo); v <= hi; v += vstep) {
    const yy = Math.round(y(v)) + 0.5
    g.strokeStyle = C["--line-soft"]
    g.beginPath()
    g.moveTo(GUTTER, yy)
    g.lineTo(w - RIGHT_PAD, yy)
    g.stroke()
    g.fillStyle = C["--fg3"]
    g.textAlign = "right"
    g.fillText(`${v} Wh`, GUTTER - 8, yy)
    g.textAlign = "left"
  }
  axis.clipPlot(g, h)
  axis.drawTicks(g, top, bottom)
  const reserve = res[0].reserve
  if (reserve != null) {
    g.strokeStyle = C["--bad"]
    g.setLineDash([4, 3])
    g.beginPath()
    g.moveTo(GUTTER, y(reserve))
    g.lineTo(w - RIGHT_PAD, y(reserve))
    g.stroke()
    g.setLineDash([])
  }
  for (const r of res) {
    g.strokeStyle = C[assetToken(run, r.asset) as keyof typeof C]
    g.lineWidth = sel.kind === "asset" && sel.id === r.asset ? 2.25 : 1.5
    g.beginPath()
    r.p.forEach(([tt, v], i) => (i ? g.lineTo(axis.x(tt), y(v)) : g.moveTo(axis.x(tt), y(v))))
    g.stroke()
  }
  const px = axis.drawPlayhead(g, t, top, bottom)
  for (const r of res) {
    const b = batteryAt(run, stageIndex, r.asset, run.epoch_s + t)
    if (!b) continue
    g.fillStyle = C[assetToken(run, r.asset) as keyof typeof C]
    g.beginPath()
    g.arc(px, y(b.value), 3.5, 0, 7)
    g.fill()
  }
  g.restore()
  // Legend with values at the playhead, and the reserve label, drawn over the plot.
  g.font = mono(10)
  res.forEach((r, i) => {
    const b = batteryAt(run, stageIndex, r.asset, run.epoch_s + t)
    if (!b) return
    const ly = top + 6 + i * 17
    g.fillStyle = C[assetToken(run, r.asset) as keyof typeof C]
    g.fillRect(GUTTER + 8, ly - 4, 8, 8)
    g.fillStyle = C["--fg2"]
    g.fillText(r.asset, GUTTER + 22, ly)
    g.fillStyle = C["--fg"]
    g.fillText(`${b.value.toFixed(2)} Wh`, GUTTER + 30 + g.measureText(r.asset).width, ly)
  })
  if (reserve != null) {
    g.fillStyle = C["--bad"]
    g.textAlign = "right"
    g.fillText(`reserve ${reserve} Wh`, w - RIGHT_PAD - 4, y(reserve) - 8)
    g.textAlign = "left"
  }
  return axis
}
