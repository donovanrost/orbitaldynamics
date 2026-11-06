import type { RunDetail, Selection } from "../types"
import { clamp, fmtClock } from "../format"
import { assetToken, executed, stageMeta, stageResources, batteryAt } from "../domain"
import { alpha, C, mono, ui } from "./canvas"

export const GUTTER = 108

/** Shared time axis for the timeline and battery charts, so they line up. */
export class TimeAxis {
  w = 1
  constructor(public run: RunDetail) {}
  x = (abs: number) => GUTTER + ((abs - this.run.epoch_s) / this.run.duration_s) * (this.w - GUTTER - 16)
  t = (x: number) => clamp(((x - GUTTER) / (this.w - GUTTER - 16)) * this.run.duration_s, 0, this.run.duration_s)

  tickStep() {
    const span = this.run.duration_s
    const px = this.w - GUTTER - 16
    return [10, 30, 60, 120, 300, 600, 900, 1800, 3600].find((s) => (s / span) * px >= 64) ?? 3600
  }

  drawTicks(g: CanvasRenderingContext2D, top: number, bottom: number) {
    g.font = mono(10)
    g.textBaseline = "middle"
    const step = this.tickStep()
    for (let s = 0; s <= this.run.duration_s; s += step) {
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

export type TimelineHit = { req: string } | { asset: string } | null

interface Row {
  kind: "req" | "asset"
  id?: string
  y: number
  h: number
  groups?: { x0: number; x1: number; ids: string[] }[]
}

export class Timeline {
  rows: Row[] = []
  axis: TimeAxis | null = null

  draw(g: CanvasRenderingContext2D, w: number, h: number, run: RunDetail, stageIndex: number, t: number, sel: Selection) {
    const axis = (this.axis = new TimeAxis(run))
    axis.w = w
    g.fillStyle = C["--panel"]
    g.fillRect(0, 0, w, h)
    const stage = run.stages[stageIndex]
    if (!stage) return
    const meta = stageMeta(run, stageIndex)
    const done = executed(run, stageIndex)
    const top = 26
    const rowH = clamp((h - top - 34) / (run.assets.length + 1), 22, 38)
    axis.drawTicks(g, top, h - 22)

    if (meta.asOf != null) {
      const x = axis.x(meta.asOf)
      g.fillStyle = alpha(C["--fg3"], 0.11)
      g.fillRect(GUTTER, top, x - GUTTER, h - top - 22)
      g.strokeStyle = C["--fg3"]
      g.setLineDash([3, 3])
      g.beginPath()
      g.moveTo(x + 0.5, top)
      g.lineTo(x + 0.5, h - 22)
      g.stroke()
      g.setLineDash([])
      g.fillStyle = C["--fg2"]
      g.font = mono(10)
      g.fillText(`as of ${fmtClock(meta.asOf - run.epoch_s)}`, x + 5, top + 8)
    }

    this.rows = []
    const rows: Row[] = [{ kind: "req", y: 0, h: 0 }, ...run.assets.map((a) => ({ kind: "asset" as const, id: a.id, y: 0, h: 0 }))]
    rows.forEach((row, i) => {
      row.y = top + 14 + i * rowH
      row.h = rowH
      const cy = row.y + rowH / 2
      g.strokeStyle = C["--line-soft"]
      g.beginPath()
      g.moveTo(0, row.y + rowH + 0.5)
      g.lineTo(w, row.y + rowH + 0.5)
      g.stroke()
      const selected = row.kind === "asset" && sel.kind === "asset" && sel.id === row.id
      if (row.kind === "asset") {
        g.fillStyle = C[assetToken(run, row.id!) as keyof typeof C]
        g.fillRect(16, cy - 4, 8, 8)
      }
      g.fillStyle = selected ? C["--fg"] : C["--fg2"]
      g.font = ui(11.5, selected ? 600 : 400)
      g.textBaseline = "middle"
      g.fillText(row.kind === "req" ? "Requests" : row.id!, row.kind === "asset" ? 30 : 16, cy)
      g.font = mono(10)
      this.rows.push(row)

      if (row.kind === "req") {
        const groups = new Map<string, { start: number; end: number; ids: string[] }>()
        for (const r of run.requests) {
          const key = `${r.start}-${r.end}`
          const gr = groups.get(key) ?? { start: r.start, end: r.end, ids: [] }
          gr.ids.push(r.id)
          groups.set(key, gr)
        }
        row.groups = []
        for (const gr of groups.values()) {
          const x0 = axis.x(gr.start)
          const x1 = axis.x(gr.end)
          const on = sel.kind === "request" && gr.ids.includes(sel.id)
          g.fillStyle = on ? alpha(C["--focus"], 0.2) : C["--line"]
          g.fillRect(x0, cy - 7, x1 - x0, 14)
          g.fillStyle = on ? C["--fg"] : C["--fg2"]
          const label = gr.ids.length > 1 ? `${gr.ids[0].replace(/-\d+$/, "")} ×${gr.ids.length}` : gr.ids[0]
          g.fillText(label, x0 + 6, cy)
          row.groups.push({ x0, x1, ids: gr.ids })
        }
        return
      }

      for (const o of meta.outages.filter((o) => o.asset === row.id)) {
        const x0 = axis.x(o.start)
        const x1 = axis.x(o.end)
        g.save()
        g.beginPath()
        g.rect(x0, row.y + 3, x1 - x0, rowH - 6)
        g.clip()
        g.strokeStyle = alpha(C["--bad"], 0.5)
        for (let k = x0 - rowH; k < x1; k += 6) {
          g.beginPath()
          g.moveTo(k, row.y + rowH)
          g.lineTo(k + rowH, row.y)
          g.stroke()
        }
        g.restore()
        g.strokeStyle = C["--bad"]
        g.strokeRect(x0 + 0.5, row.y + 3.5, x1 - x0 - 1, rowH - 7)
        g.fillStyle = C["--bad"]
        g.fillText(o.id.replace(/_/g, " "), x0 + 6, row.y + 10)
      }
      for (const o of stage.opps.filter((o) => o.asset === row.id)) {
        g.strokeStyle = alpha(C[assetToken(run, row.id!) as keyof typeof C], 0.6)
        g.lineWidth = 1
        g.strokeRect(axis.x(o.start) + 0.5, cy - 7.5, axis.x(o.end) - axis.x(o.start) - 1, 15)
      }
      for (const a of done.filter((a) => a.asset === row.id)) this.bar(g, axis, a, cy, true, sel)
      for (const a of stage.activities.filter((a) => a.asset === row.id)) this.bar(g, axis, a, cy, false, sel)
    })

    axis.drawPlayhead(g, t, top, h - 22)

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

  private bar(g: CanvasRenderingContext2D, axis: TimeAxis, a: { start: number; end: number; req: string }, cy: number, done: boolean, sel: Selection) {
    const x0 = axis.x(a.start)
    const x1 = Math.max(axis.x(a.end), x0 + 3)
    g.fillStyle = done ? C["--fg3"] : C["--sun"]
    g.fillRect(x0, cy - 6, x1 - x0, 12)
    if (sel.kind === "request" && sel.id === a.req) {
      g.strokeStyle = C["--focus"]
      g.lineWidth = 2
      g.strokeRect(x0 - 1.5, cy - 7.5, x1 - x0 + 3, 15)
      g.lineWidth = 1
    }
    g.fillStyle = C["--fg"]
    g.fillText((done ? "✓ " : "") + a.req, x1 + 5, cy)
  }

  hit(run: RunDetail, stageIndex: number, sel: Selection, x: number, y: number): TimelineHit {
    const axis = this.axis
    const stage = run.stages[stageIndex]
    if (!axis || !stage) return null
    const acts = [...stage.activities, ...executed(run, stageIndex)]
    for (const row of this.rows) {
      if (y < row.y || y > row.y + row.h) continue
      if (row.kind === "req") {
        for (const gr of row.groups ?? [])
          if (x >= gr.x0 && x <= gr.x1) {
            const cur = sel.kind === "request" ? gr.ids.indexOf(sel.id) : -1
            return { req: gr.ids[(cur + 1) % gr.ids.length] }
          }
        return null
      }
      for (const a of acts) if (a.asset === row.id && x >= axis.x(a.start) - 3 && x <= axis.x(a.end) + 50) return { req: a.req }
      if (x < GUTTER) return { asset: row.id! }
    }
    return null
  }
}

export function drawBattery(g: CanvasRenderingContext2D, w: number, h: number, run: RunDetail, stageIndex: number, t: number, sel: Selection): TimeAxis {
  const axis = new TimeAxis(run)
  axis.w = w
  g.fillStyle = C["--panel"]
  g.fillRect(0, 0, w, h)
  const res = stageResources(run, stageIndex)
  if (!res.length) return axis
  const values = res.flatMap((r) => r.p.map((p) => p[1])).concat(res.flatMap((r) => (r.reserve == null ? [] : [r.reserve])))
  const lo = Math.floor(Math.min(...values)) - 0.5
  const hi = Math.ceil(Math.max(...values)) + 0.5
  const top = 26
  const bottom = h - 20
  const y = (v: number) => bottom - ((v - lo) / (hi - lo)) * (bottom - top)
  axis.drawTicks(g, top, bottom)
  const vstep = Math.max(1, Math.ceil((hi - lo) / 6))
  g.font = mono(10)
  for (let v = Math.ceil(lo); v <= hi; v += vstep) {
    const yy = Math.round(y(v)) + 0.5
    g.strokeStyle = C["--line-soft"]
    g.beginPath()
    g.moveTo(GUTTER, yy)
    g.lineTo(w - 16, yy)
    g.stroke()
    g.fillStyle = C["--fg3"]
    g.textAlign = "right"
    g.fillText(`${v} Wh`, GUTTER - 8, yy)
    g.textAlign = "left"
  }
  const reserve = res[0].reserve
  if (reserve != null) {
    g.strokeStyle = C["--bad"]
    g.setLineDash([4, 3])
    g.beginPath()
    g.moveTo(GUTTER, y(reserve))
    g.lineTo(w - 16, y(reserve))
    g.stroke()
    g.setLineDash([])
    g.fillStyle = C["--bad"]
    g.fillText(`reserve ${reserve} Wh`, GUTTER + 6, y(reserve) - 8)
  }
  for (const r of res) {
    g.strokeStyle = C[assetToken(run, r.asset) as keyof typeof C]
    g.lineWidth = sel.kind === "asset" && sel.id === r.asset ? 2.25 : 1.5
    g.beginPath()
    r.p.forEach(([tt, v], i) => (i ? g.lineTo(axis.x(tt), y(v)) : g.moveTo(axis.x(tt), y(v))))
    g.stroke()
  }
  const px = axis.drawPlayhead(g, t, top, bottom)
  res.forEach((r, i) => {
    const b = batteryAt(run, stageIndex, r.asset, run.epoch_s + t)
    if (!b) return
    const col = C[assetToken(run, r.asset) as keyof typeof C]
    const ly = top + 6 + i * 17
    g.fillStyle = col
    g.beginPath()
    g.arc(px, y(b.value), 3.5, 0, 7)
    g.fill()
    g.fillRect(GUTTER + 8, ly - 4, 8, 8)
    g.fillStyle = C["--fg2"]
    g.fillText(r.asset, GUTTER + 22, ly)
    g.fillStyle = C["--fg"]
    g.fillText(`${b.value.toFixed(2)} Wh`, GUTTER + 30 + g.measureText(r.asset).width, ly)
  })
  return axis
}
