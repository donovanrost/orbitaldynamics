import type { RunDetail, Selection } from "../types"
import { clamp, fmtClock } from "../format"
import { assetToken, executed, stageMeta, stageResources, batteryAt } from "../domain"
import { alpha, C, mono, ui } from "./canvas"

export const GUTTER = 108
/** Height of the time-axis header, where dragging pans the view. */
export const AXIS_H = 26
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
  | { kind: "opportunity"; asset: string; req: string; start: number; end: number }
  | { kind: "outage"; asset: string; id: string; start: number; end: number; scope: string[] }
  | { kind: "window"; ids: string[]; start: number; end: number }
  | { kind: "row"; asset: string }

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

export class Timeline {
  axis: TimeAxis | null = null
  private hits: HitRect[] = []

  draw(g: CanvasRenderingContext2D, w: number, h: number, run: RunDetail, stageIndex: number, t: number, sel: Selection, view: TimeWindow) {
    const axis = (this.axis = new TimeAxis(run, view))
    axis.w = w
    this.hits = []
    g.fillStyle = C["--panel"]
    g.fillRect(0, 0, w, h)
    const stage = run.stages[stageIndex]
    if (!stage) return
    const meta = stageMeta(run, stageIndex)
    const done = executed(run, stageIndex)
    const top = AXIS_H
    const bottom = h - 22
    const rowH = clamp((h - top - 34) / (run.assets.length + 1), 22, 38)
    const selReq = sel.kind === "request" ? sel.id : null
    const rows = [{ kind: "req" as const, id: "" }, ...run.assets.map((a) => ({ kind: "asset" as const, id: a.id }))]
    const rowY = (i: number) => top + 14 + i * rowH

    // Row headers and separators, outside the plot clip.
    rows.forEach((row, i) => {
      const y = rowY(i)
      const cy = y + rowH / 2
      g.strokeStyle = C["--line-soft"]
      g.beginPath()
      g.moveTo(0, y + rowH + 0.5)
      g.lineTo(w, y + rowH + 0.5)
      g.stroke()
      const selected = row.kind === "asset" && sel.kind === "asset" && sel.id === row.id
      if (row.kind === "asset") {
        g.fillStyle = C[assetToken(run, row.id) as keyof typeof C]
        g.fillRect(16, cy - 4, 8, 8)
        this.hits.push({ x0: 0, x1: GUTTER, y0: y, y1: y + rowH, z: 0, item: { kind: "row", asset: row.id } })
      }
      g.fillStyle = selected ? C["--fg"] : C["--fg2"]
      g.font = ui(11.5, selected ? 600 : 400)
      g.textBaseline = "middle"
      g.fillText(row.kind === "req" ? "Requests" : row.id, row.kind === "asset" ? 30 : 16, cy)
    })

    axis.clipPlot(g, h)
    axis.drawTicks(g, top, bottom)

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
    {
      const cy = rowY(0) + rowH / 2
      const groups = new Map<string, { start: number; end: number; ids: string[] }>()
      for (const r of run.requests) {
        const key = `${r.start}-${r.end}`
        const gr = groups.get(key) ?? { start: r.start, end: r.end, ids: [] }
        gr.ids.push(r.id)
        groups.set(key, gr)
      }
      const list = [...groups.values()]
      list.forEach((gr, k) => {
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

    rows.slice(1).forEach((row, i) => {
      const y = rowY(i + 1)
      const cy = y + rowH / 2
      const col = C[assetToken(run, row.id) as keyof typeof C]
      for (const o of meta.outages.filter((o) => o.asset === row.id)) {
        const [x0, x1] = this.span(axis, o.start, o.end)
        g.save()
        g.beginPath()
        g.rect(x0, y + 3, x1 - x0, rowH - 6)
        g.clip()
        g.strokeStyle = alpha(C["--bad"], 0.5)
        for (let k = x0 - rowH; k < x1; k += 6) {
          g.beginPath()
          g.moveTo(k, y + rowH)
          g.lineTo(k + rowH, y)
          g.stroke()
        }
        g.restore()
        g.strokeStyle = C["--bad"]
        g.strokeRect(x0 + 0.5, y + 3.5, x1 - x0 - 1, rowH - 7)
        this.hit(x0, x1, y + 3, y + rowH - 3, 1, { kind: "outage", asset: o.asset, id: o.id, start: o.start, end: o.end, scope: o.scope })
      }
      for (const o of stage.opps.filter((o) => o.asset === row.id)) {
        const [x0, x1] = this.span(axis, o.start, o.end)
        const on = o.req === selReq
        g.strokeStyle = on ? C["--focus"] : alpha(col, 0.6)
        g.lineWidth = on ? 1.5 : 1
        g.strokeRect(x0 + 0.5, cy - 7.5, x1 - x0 - 1, 15)
        g.lineWidth = 1
        this.hit(x0, x1, cy - 8, cy + 8, 2, { kind: "opportunity", asset: o.asset, req: o.req, start: o.start, end: o.end })
      }
      for (const a of done.filter((a) => a.asset === row.id)) this.bar(g, axis, { ...a, done: true }, cy, selReq)
      for (const a of stage.activities.filter((a) => a.asset === row.id)) this.bar(g, axis, { ...a, done: false }, cy, selReq)
    })

    axis.drawPlayhead(g, t, top, bottom)
    g.restore()

    let lx = GUTTER
    const ly = h - 10
    g.font = mono(10)
    const legend = (mark: (x: number, y: number) => void, label: string) => {
      mark(lx, ly)
      g.fillStyle = C["--fg3"]
      g.fillText(label, lx + 16, ly)
      lx += 28 + g.measureText(label).width
    }
    legend((x, y) => ((g.strokeStyle = C["--fg3"]), g.strokeRect(x + 0.5, y - 4.5, 11, 9)), "opportunity")
    legend((x, y) => ((g.fillStyle = C["--sun"]), g.fillRect(x, y - 4, 11, 8)), "planned service")
    if (done.length) legend((x, y) => ((g.fillStyle = C["--fg3"]), g.fillRect(x, y - 4, 11, 8)), "executed")
    if (meta.outages.length) legend((x, y) => ((g.strokeStyle = C["--bad"]), g.strokeRect(x + 0.5, y - 4.5, 11, 9)), "outage")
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

  private bar(g: CanvasRenderingContext2D, axis: TimeAxis, a: { asset: string; req: string; start: number; end: number; done: boolean }, cy: number, selReq: string | null) {
    const [x0, x1] = this.span(axis, a.start, a.end)
    g.fillStyle = a.done ? C["--fg3"] : C["--sun"]
    g.fillRect(x0, cy - 6, x1 - x0, 12)
    if (a.req === selReq) {
      g.strokeStyle = C["--focus"]
      g.lineWidth = 2
      g.strokeRect(x0 - 1.5, cy - 7.5, x1 - x0 + 3, 15)
      g.lineWidth = 1
    }
    this.hit(x0, x1, cy - 7, cy + 7, 3, { kind: "service", ...a })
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
