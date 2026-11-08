import landGeo from "../data/land.json"
import type { RunDetail, Selection } from "../types"
import { clamp, fmtLat, fmtLon, fmtT, norm, wrap } from "../format"
import { allActivities, assetToken, eventIndex, eventToken, orbitalPeriodS, risingDirection, trackAt, targetGhosts, targetSites, visibilityAngleDeg, uplinkView, type TargetGhost, type TargetSite } from "../domain"
import { alpha, C, mono, ui } from "./canvas"

type Ring = { pts: Float32Array; minLon: number; maxLon: number }

// Natural Earth 1:110m land, flattened once into lon/lat rings.
const LAND: Ring[] = (landGeo as { features: { geometry: { type: string; coordinates: number[][][] | number[][][][] } }[] }).features.flatMap((f) => {
  const polys = (f.geometry.type === "Polygon" ? [f.geometry.coordinates] : f.geometry.coordinates) as number[][][][]
  return polys.map(([outer]) => {
    const pts = new Float32Array(outer.flat())
    let minLon = 180
    let maxLon = -180
    for (let i = 0; i < pts.length; i += 2) {
      minLon = Math.min(minLon, pts[i])
      maxLon = Math.max(maxLon, pts[i])
    }
    return { pts, minLon, maxLon }
  })
})

export interface Layers {
  night: boolean
  tracks: boolean
  beams: boolean
  mask: boolean
  labels: boolean
}

/** How much of each ground track to draw, in orbits of that spacecraft. A negative value means all of it. */
export interface TrackWindow {
  trail: number
  lead: number
}

export interface MapScene {
  run: RunDetail | null
  stage: number
  t: number
  sel: Selection
  layers: Layers
  track: TrackWindow
  /** Event types the user has hidden; everything else in the run's catalog is drawn. */
  hiddenEvents?: Record<string, boolean>
  /** A mission's authored targets, drawn in place of the run's when given (and without a run). */
  targets?: TargetSite[] | null
  /** Ground stations, and the lowest fleet altitude for the selected station's coverage circle. */
  stations?: TargetSite[] | null
  coverageAltitudeKm?: number | null
  /** Catalog sites shown while choosing ground stations: ticked, already in the mission, or available. */
  catalog?: CatalogMark[] | null
  /** Unsaved targets a generator proposes: its bounding box and each point, drawn apart from saved targets. */
  proposed?: ProposedGrid | null
}

export interface ProposedGrid {
  /** [south, north, west, east] in degrees. */
  box: [number, number, number, number]
  points: { lat: number; lon: number }[]
}

export interface CatalogMark {
  id: string
  name: string
  provider: string
  lon: number
  lat: number
  state: "picked" | "present" | "available"
}

type TrackPt = readonly [lon: number, lat: number, t: number]

/** Fading the trail in steps keeps a week of 20 s samples to a handful of strokes. */
const TRAIL_BANDS = 10
/** Opacity for a point on the trail, from 0 (oldest shown) to 1 (now). */
const trailAlpha = (freshness: number) => 0.08 + 0.92 * Math.max(0, Math.min(1, freshness)) ** 1.5

export type MapHit =
  | { kind: "asset"; id: string; lat: number; lon: number }
  | { kind: "target"; site: TargetSite }
  | { kind: "ghost"; ghost: TargetGhost }
  | { kind: "station"; site: TargetSite }
  | { kind: "catalog"; site: CatalogMark }

/** Equirectangular view of the Earth in body-fixed coordinates. */
export class MapView {
  lon = -80
  lat = 15
  k = 4 // pixels per degree
  w = 1
  h = 1
  private night = document.createElement("canvas")

  proj = (lon: number, lat: number): [number, number] => [this.w / 2 + (lon - this.lon) * this.k, this.h / 2 - (lat - this.lat) * this.k]
  unproj = (x: number, y: number): [number, number] => [this.lon + (x - this.w / 2) / this.k, this.lat - (y - this.h / 2) / this.k]
  /** A longitude moved into the 360° window around the view centre. */
  rel = (lon: number) => this.lon + norm(lon - this.lon)

  fit(run: RunDetail | null, w: number, h: number, sites?: TargetSite[] | null, stations?: TargetSite[] | null) {
    const lons: number[] = []
    const lats: number[] = []
    this.lon = sites?.[0]?.lon ?? run?.requests[0]?.lon ?? run?.tracks[0]?.p[0]?.[1] ?? 0
    if (run) {
      for (const t of run.tracks) for (const p of t.p) (lons.push(this.rel(p[1])), lats.push(p[2]))
      for (const r of run.requests) (lons.push(this.rel(r.lon)), lats.push(r.lat))
    }
    for (const t of [...(sites ?? []), ...(stations ?? [])]) (lons.push(this.rel(t.lon)), lats.push(t.lat))
    if (!lons.length) {
      this.lon = 0
      this.lat = 0
      this.k = Math.max(1, Math.min(w / 360, h / 180))
      return
    }
    const [x0, x1, y0, y1] = [Math.min(...lons), Math.max(...lons), Math.min(...lats), Math.max(...lats)]
    // Targets alone (no tracks yet) shouldn't zoom to street level around a single point.
    const most = run?.tracks.length ? 80 : 10
    this.k = clamp(Math.min((w - 120) / (x1 - x0 + 16), (h - 120) / (y1 - y0 + 8)), Math.min(w / 360, h / 180), most)
    this.lon = (x0 + x1) / 2
    this.lat = clamp((y0 + y1) / 2, -80, 80)
  }

  zoomAt(x: number, y: number, factor: number) {
    const [lon, lat] = this.unproj(x, y)
    this.k = clamp(this.k * factor, Math.min(this.w / 360, this.h / 180), 160)
    this.lon = lon - (x - this.w / 2) / this.k
    this.lat = clamp(lat + (y - this.h / 2) / this.k, -85, 85)
  }

  centerOn(lon: number, lat: number, minK = 14) {
    this.lon = this.rel(lon)
    this.lat = lat
    this.k = Math.max(this.k, minK)
  }

  private sites = (scene: MapScene) => scene.targets ?? (scene.run ? targetSites(scene.run) : [])
  /** Only a mission's authored targets can drift from where its open run served them. */
  private ghosts = (scene: MapScene) => (scene.run && scene.targets ? targetGhosts(scene.run, scene.targets) : [])

  hit(scene: MapScene, x: number, y: number): MapHit | null {
    const run = scene.run
    for (const a of run?.assets ?? []) {
      const abs = run!.epoch_s + scene.t
      const p = trackAt(run!, a.id, abs)
      if (!p) continue
      const [sx, sy] = this.proj(this.rel(p.lon), p.lat)
      if (Math.hypot(sx - x, sy - y) < 10) return { kind: "asset", id: a.id, lat: p.lat, lon: p.lon }
    }
    for (const site of scene.catalog ?? []) {
      if (site.state === "present") continue
      const [sx, sy] = this.proj(this.rel(site.lon), site.lat)
      if (Math.hypot(sx - x, sy - y) < 8) return { kind: "catalog", site }
    }
    for (const site of scene.stations ?? []) {
      const [sx, sy] = this.proj(this.rel(site.lon), site.lat)
      if (Math.hypot(sx - x, sy - y) < 10) return { kind: "station", site }
    }
    for (const site of this.sites(scene)) {
      const [sx, sy] = this.proj(this.rel(site.lon), site.lat)
      if (Math.hypot(sx - x, sy - y) < 10) return { kind: "target", site }
    }
    for (const ghost of this.ghosts(scene)) {
      const [sx, sy] = this.proj(this.rel(ghost.lon), ghost.lat)
      if (Math.hypot(sx - x, sy - y) < 10) return { kind: "ghost", ghost }
    }
    return null
  }

  draw(g: CanvasRenderingContext2D, w: number, h: number, scene: MapScene) {
    this.w = w
    this.h = h
    const { run, layers } = scene
    g.fillStyle = C["--bg"]
    g.fillRect(0, 0, w, h)
    this.drawLand(g)
    this.drawGraticule(g)
    if (!run) {
      this.drawStations(g, scene, null, 0)
      this.drawCatalog(g, scene.catalog)
      this.drawProposed(g, scene.proposed)
      return this.drawTargets(g, this.sites(scene), 0, [], scene.sel, scene.layers.labels)
    }
    const abs = run.epoch_s + scene.t
    const sun = run.tracks.length ? trackAt(run, run.tracks[0].id, abs) : null
    if (layers.night && sun) this.drawNight(g, sun.sunLon, sun.sunLat)

    const acts = allActivities(run, scene.stage)
    const sel = scene.sel
    const selReq = sel.kind === "request" ? run.requests.find((r) => r.id === sel.id) : undefined
    const maskAsset =
      scene.sel.kind === "asset" ? scene.sel.id : selReq ? acts.find((a) => a.req === selReq.id)?.asset : undefined
    if (layers.mask && maskAsset) this.drawMask(g, run, maskAsset, abs, selReq?.min_el ?? 10)
    if (layers.tracks) this.drawTracks(g, run, abs, scene.sel, scene.track, scene.hiddenEvents ?? {})
    this.drawStations(g, scene, run, abs)
    this.drawCatalog(g, scene.catalog)
    const ghosts = this.ghosts(scene)
    this.drawGhosts(g, ghosts, abs, acts)
    // A moved target's services happened at its ghost, so only the ghost lights up for them.
    const servedElsewhere = new Set(ghosts.flatMap((gh) => gh.reqs))
    this.drawTargets(g, this.sites(scene), abs, acts.filter((a) => !servedElsewhere.has(a.req)), scene.sel, layers.labels)
    this.drawSpacecraft(g, run, abs, acts, scene.sel, layers)
    this.drawProposed(g, scene.proposed)
  }

  /** A generator's proposed grid: dashed box, hollow dashed points, and an "unsaved" count. */
  private drawProposed(g: CanvasRenderingContext2D, p: ProposedGrid | null | undefined) {
    if (!p) return
    const [s, n, w, e] = p.box
    const col = C["--sun"]
    g.save()
    g.strokeStyle = col
    g.fillStyle = alpha(col, 0.07)
    g.lineWidth = 1.2
    g.setLineDash([5, 4])
    for (const off of this.copies(w, e)) {
      const [x0, y0] = this.proj(this.rel(w) + off, n)
      const [x1, y1] = this.proj(this.rel(w) + (e - w) + off, s)
      g.fillRect(x0, y0, x1 - x0, y1 - y0)
      g.strokeRect(x0, y0, x1 - x0, y1 - y0)
      g.setLineDash([])
      g.font = mono(10)
      g.textBaseline = "bottom"
      g.fillStyle = col
      g.fillText(`${p.points.length} new ${p.points.length === 1 ? "target" : "targets"} · unsaved`, x0 + 2, y0 - 3)
      g.fillStyle = alpha(col, 0.07)
      g.setLineDash([5, 4])
    }
    g.setLineDash([2, 2])
    g.lineWidth = 1.2
    for (const pt of p.points)
      for (const off of this.copies(pt.lon, pt.lon)) {
        const [x, y] = this.proj(this.rel(pt.lon) + off, pt.lat)
        g.beginPath()
        g.moveTo(x, y - 5)
        g.lineTo(x + 5, y)
        g.lineTo(x, y + 5)
        g.lineTo(x - 5, y)
        g.closePath()
        g.fillStyle = alpha(C["--panel"], 0.85)
        g.fill()
        g.strokeStyle = col
        g.stroke()
      }
    g.restore()
  }

  private drawLand(g: CanvasRenderingContext2D) {
    const [lonL] = this.unproj(0, 0)
    const [lonR] = this.unproj(this.w, 0)
    g.fillStyle = C["--land"]
    g.strokeStyle = C["--land-line"]
    g.lineWidth = 1
    for (const off of [-360, 0, 360]) {
      if (lonR < -180 + off || lonL > 180 + off) continue
      g.beginPath()
      for (const ring of LAND) {
        if (ring.maxLon + off < lonL || ring.minLon + off > lonR) continue
        for (let i = 0; i < ring.pts.length; i += 2) {
          const [x, y] = this.proj(ring.pts[i] + off, ring.pts[i + 1])
          if (i) g.lineTo(x, y)
          else g.moveTo(x, y)
        }
        g.closePath()
      }
      g.fill()
      g.stroke()
    }
  }

  private drawGraticule(g: CanvasRenderingContext2D) {
    const [lonL, latT] = this.unproj(0, 0)
    const [lonR, latB] = this.unproj(this.w, this.h)
    const step = [1, 2, 5, 10, 15, 30, 45, 90].find((s) => s * this.k >= 64) ?? 90
    g.strokeStyle = C["--grid"]
    g.lineWidth = 1
    g.beginPath()
    for (let lo = Math.ceil(lonL / step) * step; lo <= lonR; lo += step) {
      const x = Math.round(this.proj(lo, 0)[0]) + 0.5
      g.moveTo(x, 0)
      g.lineTo(x, this.h)
    }
    for (let la = Math.ceil(Math.max(latB, -90) / step) * step; la <= Math.min(latT, 90); la += step) {
      const y = Math.round(this.proj(0, la)[1]) + 0.5
      g.moveTo(0, y)
      g.lineTo(this.w, y)
    }
    g.stroke()
    g.fillStyle = C["--fg3"]
    g.font = mono(10)
    g.textBaseline = "top"
    const label = (s: string) => s.replace(".00", "")
    for (let lo = Math.ceil(lonL / step) * step; lo <= lonR; lo += step) g.fillText(label(fmtLon(wrap(lo))), this.proj(lo, 0)[0] + 4, 42)
    for (let la = Math.ceil(Math.max(latB, -90) / step) * step; la <= Math.min(latT, 90); la += step)
      g.fillText(label(fmtLat(la)), 10, this.proj(0, la)[1] + 3)
  }

  private drawNight(g: CanvasRenderingContext2D, sunLon: number, sunLat: number) {
    const cell = 6
    const nw = Math.ceil(this.w / cell)
    const nh = Math.ceil(this.h / cell)
    this.night.width = nw
    this.night.height = nh
    const ng = this.night.getContext("2d")!
    const img = ng.createImageData(nw, nh)
    const [r, gr, b] = C["--night-rgb"].split(",").map(Number)
    const maxA = parseFloat(C["--night-a"]) || 0.5
    const sl = (sunLat * Math.PI) / 180
    const sinS = Math.sin(sl)
    const cosS = Math.cos(sl)
    for (let j = 0; j < nh; j++) {
      const lat = (this.unproj(0, j * cell + cell / 2)[1] * Math.PI) / 180
      const sa = Math.sin(lat)
      const ca = Math.cos(lat)
      for (let i = 0; i < nw; i++) {
        const lon = this.unproj(i * cell + cell / 2, 0)[0]
        const el = (Math.asin(sa * sinS + ca * cosS * Math.cos(((lon - sunLon) * Math.PI) / 180)) * 180) / Math.PI
        // Fade through civil, nautical and astronomical twilight to full night at −18°.
        const f = el > 0.8 ? 0 : clamp((0.8 - el) / 18.8, 0, 1)
        const o = (j * nw + i) * 4
        img.data[o] = r
        img.data[o + 1] = gr
        img.data[o + 2] = b
        img.data[o + 3] = Math.round(255 * maxA * Math.pow(f, 0.55))
      }
    }
    ng.putImageData(img, 0, 0)
    g.imageSmoothingEnabled = true
    g.drawImage(this.night, 0, 0, nw * cell, nh * cell)
  }

  private drawMask(g: CanvasRenderingContext2D, run: RunDetail, assetId: string, abs: number, elevation: number) {
    const asset = run.assets.find((a) => a.id === assetId)
    const p = trackAt(run, assetId, abs)
    if (!asset || !p) return
    const ang = (visibilityAngleDeg(asset.altitude_km, elevation) * Math.PI) / 180
    const lo0 = this.rel(p.lon)
    this.circlePath(g, lo0, p.lat, ang)
    const col = C[assetToken(run, assetId) as keyof typeof C]
    g.fillStyle = alpha(col, 0.08)
    g.fill()
    g.setLineDash([4, 4])
    g.strokeStyle = alpha(col, 0.7)
    g.lineWidth = 1
    g.stroke()
    g.setLineDash([])
    const [lx, ly] = this.proj(lo0, p.lat + (ang * 180) / Math.PI)
    g.fillStyle = col
    g.font = mono(10)
    g.textAlign = "center"
    g.textBaseline = "bottom"
    g.fillText(`${elevation}° elevation mask`, lx, ly - 4)
    g.textAlign = "left"
  }

  /** A small circle of angular radius `ang` (radians) around a ground point, as a closed path. */
  private circlePath(g: CanvasRenderingContext2D, lon: number, lat: number, ang: number) {
    const la1 = (lat * Math.PI) / 180
    const lo0 = this.rel(lon)
    g.beginPath()
    let prev: number | null = null
    for (let b = 0; b <= 360; b += 4) {
      const br = (b * Math.PI) / 180
      const la2 = Math.asin(Math.sin(la1) * Math.cos(ang) + Math.cos(la1) * Math.sin(ang) * Math.cos(br))
      let lo2 = lo0 + (Math.atan2(Math.sin(br) * Math.sin(ang) * Math.cos(la1), Math.cos(ang) - Math.sin(la1) * Math.sin(la2)) * 180) / Math.PI
      if (prev != null) lo2 = prev + norm(lo2 - prev)
      prev = lo2
      const [x, y] = this.proj(lo2, (la2 * 180) / Math.PI)
      if (b) g.lineTo(x, y)
      else g.moveTo(x, y)
    }
    g.closePath()
  }

  /**
   * Ground stations: a triangle each, the selected one's coverage circle for the fleet's lowest
   * altitude, and a link line to every spacecraft in contact at the playhead.
   */
  /** Catalog sites while picking: small open triangles, filled once ticked; ticked ones are labelled. */
  private drawCatalog(g: CanvasRenderingContext2D, marks: CatalogMark[] | null | undefined) {
    if (!marks?.length) return
    g.save()
    g.font = mono(10)
    g.textBaseline = "middle"
    for (const m of marks) {
      if (m.state === "present") continue // drawn as a mission station already
      for (const off of this.copies(m.lon, m.lon)) {
        const [x, y] = this.proj(this.rel(m.lon) + off, m.lat)
        const picked = m.state === "picked"
        g.beginPath()
        g.moveTo(x, y - 4.5)
        g.lineTo(x + 4, y + 3)
        g.lineTo(x - 4, y + 3)
        g.closePath()
        g.fillStyle = picked ? C["--focus"] : alpha(C["--panel"], 0.8)
        g.fill()
        g.strokeStyle = picked ? C["--focus"] : alpha(C["--fg2"], 0.8)
        g.lineWidth = 1.2
        g.stroke()
        if (picked) {
          g.fillStyle = C["--focus"]
          g.fillText(m.name, x + 8, y)
        }
      }
    }
    g.restore()
  }

  private drawStations(g: CanvasRenderingContext2D, scene: MapScene, run: RunDetail | null, abs: number) {
    const stations = scene.stations ?? []
    if (!stations.length) return
    const col = C["--ev-comm"]
    const sel = scene.sel
    const selected = sel.kind === "station" ? stations.find((s) => s.id === sel.id) : undefined
    if (selected && scene.coverageAltitudeKm != null && scene.layers.mask) {
      const ang = (visibilityAngleDeg(scene.coverageAltitudeKm, selected.minElevation ?? 5) * Math.PI) / 180
      this.circlePath(g, selected.lon, selected.lat, ang)
      g.fillStyle = alpha(col, 0.07)
      g.fill()
      g.setLineDash([4, 4])
      g.strokeStyle = alpha(col, 0.75)
      g.lineWidth = 1
      g.stroke()
      g.setLineDash([])
    }
    if (run && !scene.hiddenEvents?.["station_contact"]) {
      // During the pass that carries the selected request's command, its link stands out.
      const sel = scene.sel
      const act = sel.kind === "request" ? run.stages[scene.stage]?.activities.find((a) => a.req === sel.id) : undefined
      const carrying = sel.kind === "request" && act ? uplinkView(run, sel.id, act)?.carrying : null
      g.save()
      g.setLineDash([6, 3])
      for (const e of run.events) {
        if (e.type !== "station_contact" || e.end == null || abs < e.start || abs > e.end) continue
        const st = stations.find((s) => s.id === e.station)
        const p = e.asset && trackAt(run, e.asset, abs)
        if (!st || !p) continue
        const on = !!carrying && carrying.asset === e.asset && carrying.station === e.station && Math.abs(carrying.start - e.start) < 1
        g.strokeStyle = on ? C["--sun"] : col
        g.lineWidth = on ? 2.5 : 1.5
        const [x0, y0] = this.proj(this.rel(p.lon), p.lat)
        const [x1, y1] = this.proj(this.rel(st.lon), st.lat)
        g.beginPath()
        g.moveTo(x0, y0)
        g.lineTo(x1, y1)
        g.stroke()
      }
      g.restore()
    }
    g.font = mono(10)
    g.textBaseline = "middle"
    for (const st of stations) {
      const [x, y] = this.proj(this.rel(st.lon), st.lat)
      const on = st.id === selected?.id
      g.beginPath()
      g.moveTo(x, y - 6)
      g.lineTo(x + 5.5, y + 4)
      g.lineTo(x - 5.5, y + 4)
      g.closePath()
      g.fillStyle = on ? col : C["--panel"]
      g.fill()
      g.strokeStyle = on ? C["--focus"] : col
      g.lineWidth = on ? 2 : 1.5
      g.stroke()
      if (scene.layers.labels) {
        g.fillStyle = on ? C["--fg"] : col
        g.fillText(st.site, x + 10, y)
      }
    }
  }

  /**
   * Offsets (multiples of 360°) at which a span of unwrapped longitudes must be drawn so that
   * every world copy in view shows it, matching how the land is repeated.
   */
  private copies(minLon: number, maxLon: number): number[] {
    const [lonL] = this.unproj(0, 0)
    const [lonR] = this.unproj(this.w, 0)
    const out: number[] = []
    for (let n = Math.floor((lonL - maxLon) / 360); n <= Math.ceil((lonR - minLon) / 360); n++) out.push(n * 360)
    return out
  }

  private drawTracks(g: CanvasRenderingContext2D, run: RunDetail, abs: number, sel: Selection, win: TrackWindow, hidden: Record<string, boolean>) {
    for (const t of run.tracks) {
      const asset = run.assets.find((a) => a.id === t.id)
      const col = C[assetToken(run, t.id) as keyof typeof C]
      const selected = sel.kind === "asset" && sel.id === t.id
      // Unwrap so each pass is one continuous line. A multi-orbit track then spans more than
      // 360° and is drawn once per world copy, so later passes sit over the right coastline.
      let prev: number | null = null
      const pts: TrackPt[] = t.p.map((p) => {
        const l: number = prev == null ? this.rel(p[1]) : prev + norm(p[1] - prev)
        prev = l
        return [l, p[2], p[0]]
      })
      if (pts.length < 2) continue

      const period = asset ? orbitalPeriodS(asset.altitude_km) : run.duration_s
      const trailS = win.trail < 0 ? Infinity : win.trail * period
      const leadS = win.lead < 0 ? Infinity : win.lead * period
      const past = this.slice(run, t.id, pts, abs - trailS, abs)
      const ahead = leadS > 0 ? this.slice(run, t.id, pts, abs, abs + leadS) : []
      const shown = [...past, ...ahead]
      if (!shown.length) continue
      const lons = shown.map((p) => p[0])
      const t0 = abs - trailS
      const bands = Number.isFinite(trailS)
        ? Array.from({ length: TRAIL_BANDS }, (_, b) => ({
            pts: this.slice(run, t.id, pts, t0 + (trailS * b) / TRAIL_BANDS, t0 + (trailS * (b + 1)) / TRAIL_BANDS),
            alpha: trailAlpha((b + 1) / TRAIL_BANDS),
          }))
        : null
      // Labels fade with the line they sit on; projected times stay at the dashed line's weight.
      const tickAlpha = (tt: number) => (tt > abs ? 0.6 : Number.isFinite(trailS) ? trailAlpha(1 - (abs - tt) / trailS) : 1)

      for (const off of this.copies(Math.min(...lons), Math.max(...lons))) {
        const stroke = (seq: TrackPt[]) => {
          if (seq.length < 2) return
          g.beginPath()
          seq.forEach(([l, la], i) => (i ? g.lineTo(...this.proj(l + off, la)) : g.moveTo(...this.proj(l + off, la))))
          g.stroke()
        }
        g.lineWidth = selected ? 2 : 1.5
        g.lineCap = "round"
        // Projection: where the spacecraft will be, dashed and lighter than the trail.
        g.setLineDash([5, 5])
        g.strokeStyle = alpha(col, 0.55)
        stroke(ahead)
        g.setLineDash([])
        // Trail: opacity falls with age, so older passes recede instead of piling up.
        if (bands) {
          for (const band of bands) {
            g.strokeStyle = alpha(col, band.alpha)
            stroke(band.pts)
          }
        } else {
          g.strokeStyle = col
          stroke(past)
        }
        if (selected) {
          this.drawTrackEvents(g, run, t.id, pts, shown, off, hidden)
          this.drawTicks(g, run, shown, off, col, tickAlpha)
        }
      }
    }
  }

  /** Track points between two times, with interpolated end points on the unwrapped line. */
  private slice(run: RunDetail, id: string, pts: TrackPt[], from: number, to: number): TrackPt[] {
    const start = Math.max(from, pts[0][2])
    const end = Math.min(to, pts[pts.length - 1][2])
    if (end <= start) return []
    const at = (time: number, near: TrackPt): TrackPt | null => {
      const p = trackAt(run, id, time)
      return p ? [near[0] + norm(p.lon - near[0]), p.lat, time] : null
    }
    const inner = pts.filter((p) => p[2] > start && p[2] < end)
    const before = [...pts].reverse().find((p) => p[2] <= start) ?? pts[0]
    const a = at(start, before)
    const b = at(end, inner.length ? inner[inner.length - 1] : (a ?? before))
    return [...(a ? [a] : []), ...inner, ...(b ? [b] : [])]
  }

  /**
   * Events of the selected spacecraft along its visible track: intervals as a wide translucent
   * band over that stretch, instants as direction markers. Only the selected spacecraft, so a
   * fleet's events never bury the map.
   */
  private drawTrackEvents(g: CanvasRenderingContext2D, run: RunDetail, id: string, pts: TrackPt[], shown: TrackPt[], off: number, hidden: Record<string, boolean>) {
    if (shown.length < 2) return
    const t0 = shown[0][2]
    const t1 = shown[shown.length - 1][2]
    for (const e of eventIndex(run).byAsset.get(id) ?? []) {
      const type = run.event_types.find((x) => x.id === e.type)
      // Only events about the spacecraft itself; per-target events belong to the request view.
      if (!type || hidden[type.id] || !["asset", "asset_station"].includes(type.subject) || e.start > t1 || (e.end ?? e.start) < t0) continue
      const col = C[eventToken(type) as keyof typeof C] ?? C["--fg3"]
      if (e.end != null) {
        const seg = this.slice(run, id, pts, Math.max(e.start, t0), Math.min(e.end, t1))
        if (seg.length < 2) continue
        g.save()
        g.strokeStyle = alpha(col, 0.35)
        g.lineWidth = 7
        g.lineCap = "butt"
        g.beginPath()
        seg.forEach(([l, la], i) => (i ? g.lineTo(...this.proj(l + off, la)) : g.moveTo(...this.proj(l + off, la))))
        g.stroke()
        g.restore()
      } else {
        const [p] = this.slice(run, id, pts, e.start, e.start + 1e-3)
        if (!p) continue
        const [x, y] = this.proj(p[0] + off, p[1])
        const up = risingDirection(e.direction)
        g.fillStyle = col
        g.strokeStyle = C["--bg"]
        g.lineWidth = 1.5
        g.beginPath()
        if (up) (g.moveTo(x, y - 5), g.lineTo(x + 4.5, y + 3.5), g.lineTo(x - 4.5, y + 3.5))
        else (g.moveTo(x, y + 5), g.lineTo(x + 4.5, y - 3.5), g.lineTo(x - 4.5, y - 3.5))
        g.closePath()
        g.stroke()
        g.fill()
      }
    }
  }

  private drawTicks(g: CanvasRenderingContext2D, run: RunDetail, shown: TrackPt[], off: number, col: string, fade: (t: number) => number) {
    g.font = mono(10)
    g.textBaseline = "middle"
    const span = shown[shown.length - 1][2] - shown[0][2]
    const every = [60, 120, 300, 600, 1200, 1800, 3600, 7200, 21600].find((s) => span / s <= 24) ?? 21600
    for (const [l, la, tt] of shown) {
      const rel = Math.round(tt - run.epoch_s)
      if (rel % every !== 0) continue
      const [x, y] = this.proj(l + off, la)
      g.fillStyle = alpha(col, fade(tt))
      g.beginPath()
      g.arc(x, y, 2, 0, 7)
      g.fill()
      g.fillText(fmtT(rel), x + 7, y)
    }
  }

  /** Where the open run served targets that have since moved: dashed, and tied to the new spot. */
  private drawGhosts(g: CanvasRenderingContext2D, ghosts: TargetGhost[], abs: number, acts: ReturnType<typeof allActivities>) {
    if (!ghosts.length) return
    g.save()
    g.setLineDash([3, 3])
    for (const gh of ghosts) {
      const [x, y] = this.proj(this.rel(gh.lon), gh.lat)
      if (gh.to) {
        const [tx, ty] = this.proj(this.rel(gh.to.lon), gh.to.lat)
        g.strokeStyle = alpha(C["--fg3"], 0.8)
        g.lineWidth = 1
        g.beginPath()
        g.moveTo(x, y)
        g.lineTo(tx, ty)
        g.stroke()
      }
      const active = acts.some((a) => gh.reqs.includes(a.req) && a.start <= abs && abs <= a.end)
      g.save()
      g.translate(x, y)
      g.rotate(Math.PI / 4)
      g.strokeStyle = active ? C["--sun"] : C["--fg3"]
      g.lineWidth = 1.3
      g.strokeRect(-4, -4, 8, 8)
      g.restore()
    }
    g.restore()
  }

  private drawTargets(g: CanvasRenderingContext2D, sites: TargetSite[], abs: number, acts: ReturnType<typeof allActivities>, sel: Selection, labels: boolean) {
    g.font = mono(10)
    const isOn = (site: TargetSite) => (sel.kind === "request" && site.reqs.includes(sel.id)) || (sel.kind === "target" && sel.id === site.id)
    // Markers first, then labels: selected first, each skipped where it would cover a marker
    // or a label already drawn.
    const pts = sites.map((site) => ({ site, on: isOn(site), xy: this.proj(this.rel(site.lon), site.lat) }))
    for (const { site, on, xy: [x, y] } of pts) {
      const active = acts.some((a) => site.reqs.includes(a.req) && a.start <= abs && abs <= a.end)
      g.save()
      g.translate(x, y)
      g.rotate(Math.PI / 4)
      g.fillStyle = active ? C["--sun"] : C["--panel"]
      g.strokeStyle = active ? C["--sun"] : on ? C["--focus"] : C["--fg2"]
      g.lineWidth = on ? 2 : 1.4
      g.fillRect(-4, -4, 8, 8)
      g.strokeRect(-4, -4, 8, 8)
      g.restore()
      if (on) {
        g.beginPath()
        g.arc(x, y, 11, 0, 7)
        g.strokeStyle = C["--focus"]
        g.lineWidth = 1.5
        g.stroke()
      }
    }
    if (!labels) return
    type Box = [number, number, number, number]
    const overlaps = (a: Box, b: Box) => a[0] < b[2] && b[0] < a[2] && a[1] < b[3] && b[1] < a[3]
    const markers: Box[] = pts.map(({ xy: [x, y] }) => [x - 7, y - 7, x + 7, y + 7])
    const placed: Box[] = []
    g.textBaseline = "middle"
    for (const { site, on, xy: [x, y] } of [...pts].sort((a, b) => Number(b.on) - Number(a.on))) {
      // The request count is dropped before the whole label is.
      const texts = site.reqs.length === 1 ? [site.site] : [`${site.site} · ${site.reqs.length || "no"} requests`, site.site]
      const fits = (text: string): Box | null => {
        const box: Box = [x + 12, y - 7, x + 16 + g.measureText(text).width, y + 7]
        return on || !(placed.some((p) => overlaps(box, p)) || markers.some((m) => overlaps(box, m))) ? box : null
      }
      const text = texts.find((t) => fits(t))
      if (!text) continue
      placed.push(fits(text)!)
      g.fillStyle = on ? C["--fg"] : C["--fg2"]
      g.fillText(text, x + 14, y)
    }
  }

  private drawSpacecraft(g: CanvasRenderingContext2D, run: RunDetail, abs: number, acts: ReturnType<typeof allActivities>, sel: Selection, layers: Layers) {
    for (const a of run.assets) {
      const p = trackAt(run, a.id, abs)
      if (!p) continue
      const [x, y] = this.proj(this.rel(p.lon), p.lat)
      const col = C[assetToken(run, a.id) as keyof typeof C]
      const act = acts.find((v) => v.asset === a.id && v.start <= abs && abs <= v.end)
      const req = act && run.requests.find((r) => r.id === act.req)
      if (req && layers.beams) {
        const [tx, ty] = this.proj(this.rel(req.lon), req.lat)
        g.save()
        g.strokeStyle = C["--sun"]
        g.lineWidth = 2
        g.shadowColor = C["--sun"]
        g.shadowBlur = 10
        g.beginPath()
        g.moveTo(x, y)
        g.lineTo(tx, ty)
        g.stroke()
        g.restore()
      }
      if (sel.kind === "asset" && sel.id === a.id) {
        g.beginPath()
        g.arc(x, y, 10, 0, 7)
        g.strokeStyle = C["--focus"]
        g.lineWidth = 1.5
        g.stroke()
      }
      g.beginPath()
      g.arc(x, y, 4.5, 0, 7)
      g.fillStyle = col
      g.fill()
      g.lineWidth = 2
      g.strokeStyle = C["--bg"]
      g.stroke()
      if (layers.labels) {
        g.fillStyle = C["--fg"]
        g.font = ui(11, 500)
        g.textBaseline = "middle"
        g.fillText(a.id, x - 14 - g.measureText(a.id).width, y)
      }
    }
  }
}
