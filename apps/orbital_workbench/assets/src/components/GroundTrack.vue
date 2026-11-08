<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from "vue"
import Icon from "./Icon.vue"
import { store, select, showMenu, openStudy, setDraft, addTargetAt, addStationAt, reviewing, referenceRun } from "../store"
import { applyDrafts, fieldKey } from "../mission"
import type { MissionDocument } from "../types"
import type { TargetSite } from "../domain"
import { LAYER_LABELS, mapControls } from "../commands"
import { MapView, type CatalogMark, type MapHit } from "../draw/map"
import { paletteVersion, sizeCanvas } from "../draw/canvas"
import { trackAt } from "../domain"
import { clamp, fmtLat, fmtLon, wrap, fmtRunTime } from "../format"
import { cursor } from "./cursor"

const canvas = ref<HTMLCanvasElement>()
const view = new MapView()
const tip = ref<{ x: number; y: number; hit: MapHit } | null>(null)
const scale = ref("")
let frame = 0
let fitted: string | null = null
// An open mission draws its authored targets, unsaved moves included, so they can be placed
// and dragged before (and between) runs.
const mission = computed(() => {
  const study = openStudy()
  // Review is read-only: the map shows the run's sites and nothing can be dragged or placed.
  return study?.document && !reviewing() ? study : null
})
const drafted = computed<MissionDocument | null>(() => {
  const study = mission.value
  if (!study) return null
  try {
    return applyDrafts(study.document!, store.drafts[`study:${study.id}`]).doc
  } catch {
    return study.document! // an unparsable edit elsewhere: show the saved positions
  }
})
const stations = computed<TargetSite[] | null>(() => {
  const list = drafted.value ? drafted.value.stations ?? [] : store.run?.stations ?? []
  return list.map((s) => ({ id: s.id, site: s.name, lat: s.latitude_deg, lon: s.longitude_deg, reqs: [], minElevation: s.minimum_elevation_deg }))
})
/** Coverage circles are drawn for the lowest spacecraft, which sees the least. */
const coverageAltitudeKm = computed(() => {
  const alts = drafted.value ? drafted.value.fleet.map((g) => g.altitude_km) : store.run?.assets.map((a) => a.altitude_km) ?? []
  return alts.length ? Math.min(...alts) : null
})
const sites = computed<TargetSite[] | null>(() => {
  const doc = drafted.value
  if (!doc) return null
  return doc.targets.map((t) => ({
    id: t.id,
    site: t.name,
    lat: t.latitude_deg,
    lon: t.longitude_deg,
    reqs: doc.requests.filter((r) => r.target === t.id).map((r) => r.id),
  }))
})
/** While choosing ground stations, every catalog site is on the map and clicking one ticks it. */
const catalog = computed<CatalogMark[] | null>(() => {
  if (store.sel.kind !== "pick-stations") return null
  const present = new Set((drafted.value?.stations ?? []).map((s) => s.site_id).filter(Boolean))
  const picked = new Set(store.stationPick)
  const shown = new Set(store.stationShown)
  return store.groundSites.filter((s) => shown.has(s.id) || picked.has(s.id)).map((s) => ({
    id: s.id,
    name: s.name,
    provider: s.provider,
    lon: s.longitude_deg,
    lat: s.latitude_deg,
    state: present.has(s.id) ? "present" : picked.has(s.id) ? "picked" : "available",
  }))
})
const placing = ref(false)
const reference = computed(referenceRun)
const scene = () => ({ run: store.run, stage: store.stage, t: store.t, sel: store.sel, layers: store.layers, track: store.track, hiddenEvents: store.hiddenEvents, targets: sites.value, stations: stations.value, coverageAltitudeKm: coverageAltitudeKm.value, catalog: catalog.value, proposed: store.sel.kind === "generate" ? store.gridPreview : null })

const TRAILS = [
  { v: 0.25, label: "¼ orbit" },
  { v: 0.5, label: "½ orbit" },
  { v: 1, label: "1 orbit" },
  { v: 3, label: "3 orbits" },
  { v: 15, label: "1 day (15 orbits)" },
  { v: -1, label: "Whole run" },
]
const LEADS = [{ v: 0, label: "Off" }, ...TRAILS.slice(0, 3), { v: -1, label: "Rest of run" }]
const short = (v: number, none: string) => (v < 0 ? "all" : v === 0 ? none : (TRAILS.find((o) => o.v === v)?.label.split(" (")[0] ?? `${v} orbits`))
const trackLabel = computed(() => `Track: ${short(store.track.trail, "none")} back · ${short(store.track.lead, "none")} ahead`)
function trackMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  showMenu(r.left, r.bottom + 4, [
    { heading: "Trail · fades with age" },
    ...TRAILS.map((o) => ({ label: `${store.track.trail === o.v ? "✓ " : "   "}${o.label}`, run: () => (store.track.trail = o.v) })),
    { sep: true },
    { heading: "Projection · dashed, ahead" },
    ...LEADS.map((o) => ({ label: `${store.track.lead === o.v ? "✓ " : "   "}${o.label}`, run: () => (store.track.lead = o.v) })),
  ])
}

function draw() {
  frame = 0
  const cv = canvas.value
  if (!cv || store.view !== "map") return
  const [w, h, g] = sizeCanvas(cv)
  // Refit when a run's tracks arrive, not only when a different run opens.
  const key = `${store.run?.id ?? "none"}:${store.run?.tracks.length ?? 0}:${mission.value?.id ?? ""}`
  if (fitted !== key && w > 1) {
    view.w = w
    view.h = h
    view.fit(store.run, w, h, sites.value, stations.value)
    fitted = key
  }
  view.draw(g, w, h, scene())
  scale.value = `${Math.round((111.195 / view.k) * 100).toLocaleString()} km / 100 px at the equator`
}
const redraw = () => (frame ||= requestAnimationFrame(draw))

watch(() => [store.run, store.run?.status, store.stage, store.t, store.sel, store.view, paletteVersion.value], redraw)
watch(() => [store.layers, store.track, store.hiddenEvents], redraw, { deep: true })
watch([sites, stations, coverageAltitudeKm, catalog, () => store.gridPreview], redraw)
watch(mission, (m) => !m && (placing.value = false))

function fit() {
  const cv = canvas.value
  if (!cv) return
  const r = cv.getBoundingClientRect()
  // While choosing ground stations, the catalog sites on show are part of what to fit.
  const marks = (catalog.value ?? []).map((m) => ({ id: m.id, site: m.name, lat: m.lat, lon: m.lon, reqs: [] as string[] }))
  // So does a proposed target grid's box.
  const p = store.sel.kind === "generate" ? store.gridPreview : null
  if (p) for (const [lat, lon] of [[p.box[0], p.box[2]], [p.box[1], p.box[3]]]) marks.push({ id: "", site: "", lat, lon, reqs: [] })
  view.fit(store.run, r.width, r.height, sites.value, [...(stations.value ?? []), ...marks])
  redraw()
}
watch(
  () => store.sel.kind === "pick-stations",
  (picking) => picking && nextTick(fit),
)
/** Frames one [south, north, west, east] box, such as a proposed target grid. */
function frameBox(box: [number, number, number, number]) {
  const cv = canvas.value
  if (!cv) return
  const r = cv.getBoundingClientRect()
  const corners = [[box[0], box[2]], [box[1], box[3]]].map(([lat, lon]) => ({ id: "", site: "", lat, lon, reqs: [] as string[] }))
  store.view = store.view === "runs" ? "map" : store.view
  view.fit(null, r.width, r.height, corners, [])
  redraw()
}
function focus() {
  store.view = "map"
  const run = store.run
  const sel = store.sel
  const target =
    sel.kind === "target" ? sites.value?.find((t) => t.id === sel.id) : sel.kind === "station" ? stations.value?.find((t) => t.id === sel.id) : undefined
  if (target) return view.centerOn(target.lon, target.lat), redraw()
  if (!run) return fit()
  if (store.sel.kind === "asset") {
    const p = trackAt(run, store.sel.id, run.epoch_s + store.t)
    if (p) view.centerOn(p.lon, p.lat)
  } else if (store.sel.kind === "request") {
    const id = store.sel.id
    const r = run.requests.find((x) => x.id === id)
    if (r) view.centerOn(r.lon, r.lat)
  } else return fit()
  redraw()
}

let drag: { x: number; y: number; lon: number; lat: number; moved: boolean; item?: { kind: "target" | "station"; id: string } } | null = null
const round4 = (v: number) => +v.toFixed(4)
const ground = (x: number, y: number) => {
  const [lon, lat] = view.unproj(x, y)
  return [round4(wrap(lon)), round4(clamp(lat, -89, 89))] as const
}
/** Moves a mission target or station as an unsaved edit, like typing into its fields. */
function moveItem(item: { kind: "target" | "station"; id: string }, x: number, y: number) {
  const study = mission.value!
  const list = item.kind === "target" ? study.document!.targets : study.document!.stations ?? []
  const saved = list.find((t) => t.id === item.id)
  if (!saved) return
  const [lon, lat] = ground(x, y)
  const key = `study:${study.id}`
  setDraft(key, fieldKey(item.kind, item.id, "latitude_deg"), String(lat), String(saved.latitude_deg))
  setDraft(key, fieldKey(item.kind, item.id, "longitude_deg"), String(lon), String(saved.longitude_deg))
}
const local = (e: PointerEvent | WheelEvent) => {
  const r = canvas.value!.getBoundingClientRect()
  return [e.clientX - r.left, e.clientY - r.top] as const
}
function down(e: PointerEvent) {
  if (e.button !== 0) return
  const [x, y] = local(e)
  const hit = mission.value ? view.hit(scene(), x, y) : null
  const item =
    (hit?.kind === "target" || hit?.kind === "station") && hit.site.id ? { kind: hit.kind, id: hit.site.id } : undefined
  drag = { x: e.clientX, y: e.clientY, lon: view.lon, lat: view.lat, moved: false, item }
  canvas.value!.setPointerCapture(e.pointerId)
}
function move(e: PointerEvent) {
  const [x, y] = local(e)
  if (drag) {
    const dx = e.clientX - drag.x
    const dy = e.clientY - drag.y
    if (Math.abs(dx) + Math.abs(dy) > 3) drag.moved = true
    if (drag.moved && drag.item) {
      tip.value = null
      return moveItem(drag.item, x, y)
    }
    if (drag.moved) {
      view.lon = drag.lon - dx / view.k
      view.lat = clamp(drag.lat + dy / view.k, -85, 85)
      tip.value = null
      return redraw()
    }
  }
  const [lon, lat] = view.unproj(x, y)
  cursor.text = `cursor ${fmtLat(clamp(lat, -90, 90))} ${fmtLon(wrap(lon))}`
  const hit = view.hit(scene(), x, y)
  tip.value = hit ? { x, y, hit } : null
}
function up(e: PointerEvent) {
  if (drag?.item) select({ kind: drag.item.kind, id: drag.item.id })
  else if (drag && !drag.moved) {
    const [x, y] = local(e)
    const hit = view.hit(scene(), x, y)
    if (hit?.kind === "catalog") {
      const id = hit.site.id
      store.stationPick = store.stationPick.includes(id) ? store.stationPick.filter((x) => x !== id) : [...store.stationPick, id]
    } else if (hit?.kind === "asset") select({ kind: "asset", id: hit.id })
    else if (hit?.kind === "target" && hit.site.id) select({ kind: "target", id: hit.site.id })
    else if (hit?.kind === "ghost") hit.ghost.to?.id ? select({ kind: "target", id: hit.ghost.to.id }) : select({ kind: "request", id: hit.ghost.reqs[0] })
    else if (!hit && placing.value && mission.value) addTargetAt(mission.value.id, ...ground(x, y))
    else if (hit?.kind === "target") {
      const reqs = hit.site.reqs
      const cur = store.sel.kind === "request" ? reqs.indexOf(store.sel.id) : -1
      select({ kind: "request", id: reqs[(cur + 1) % reqs.length] })
    } else if (store.sel.kind !== "study" && store.openStudyId) select({ kind: "study", id: store.openStudyId })
  }
  drag = null
}
function wheel(e: WheelEvent) {
  e.preventDefault()
  const [x, y] = local(e)
  view.zoomAt(x, y, Math.exp(-e.deltaY * 0.0015))
  redraw()
}
const zoom = (f: number) => (view.zoomAt(view.w / 2, view.h / 2, f), redraw())
const leave = () => ((tip.value = null), (cursor.text = ""))

function contextMenu(e: MouseEvent) {
  const study = mission.value
  if (!study) return
  e.preventDefault()
  const r = canvas.value!.getBoundingClientRect()
  const [lon, lat] = ground(e.clientX - r.left, e.clientY - r.top)
  showMenu(e.clientX, e.clientY, [
    { heading: `${fmtLat(lat)} ${fmtLon(lon)}` },
    { label: "Add target here", run: () => addTargetAt(study.id, lon, lat) },
    { label: "Add target and request here", run: () => addTargetAt(study.id, lon, lat, true) },
    { label: "Add ground station here", run: () => addStationAt(study.id, lon, lat) },
    { sep: true },
    { label: placing.value ? "Stop placing targets" : "Place targets by clicking", run: () => (placing.value = !placing.value) },
  ])
}
const escape = (e: KeyboardEvent) => e.key === "Escape" && (placing.value = false)
window.addEventListener("keydown", escape)
onUnmounted(() => window.removeEventListener("keydown", escape))

let ro: ResizeObserver
onMounted(() => {
  mapControls.fit = fit
  mapControls.frame = frameBox
  mapControls.focus = focus
  ro = new ResizeObserver(redraw)
  ro.observe(canvas.value!)
  redraw()
})
onUnmounted(() => ro.disconnect())
</script>

<template>
  <section class="map-view">
    <canvas
      id="map"
      ref="canvas"
      :class="{ panning: drag?.moved && !drag?.item }"
      :style="{ cursor: drag?.item ? 'grabbing' : (tip?.hit.kind === 'target' || tip?.hit.kind === 'station') && tip.hit.site.id && mission ? 'move' : tip ? 'pointer' : placing ? 'crosshair' : undefined }"
      role="img"
      aria-label="Ground tracks, targets and spacecraft at the playhead time"
      @pointerdown="down"
      @pointermove="move"
      @pointerup="up"
      @pointerleave="leave"
      @wheel="wheel"
      @dblclick="fit"
      @contextmenu="contextMenu"
    ></canvas>
    <div class="float layers">
      <button
        v-for="(label, key) in LAYER_LABELS"
        :key="key"
        class="chip"
        :aria-pressed="store.layers[key]"
        @click="store.layers[key] = !store.layers[key]"
      >
        <i></i>{{ label }}
      </button>
      <button
        v-if="mission"
        class="chip"
        :aria-pressed="placing"
        title="Click the map to add targets; drag a target to move it. Esc stops."
        @click="placing = !placing"
      >
        <i></i>Place targets
      </button>
      <button v-if="store.layers.tracks" class="chip track-chip" aria-haspopup="menu" title="How much of each ground track to show" @click="trackMenu">
        <svg class="i" aria-hidden="true"><use href="#i-chev" /></svg>{{ trackLabel }}
      </button>
    </div>
    <div class="float zoom">
      <button title="Zoom in" @click="zoom(1.4)"><Icon name="plus" /></button>
      <button title="Zoom out" @click="zoom(1 / 1.4)"><Icon name="minus" /></button>
      <button title="Fit to mission (double-click)" @click="fit"><Icon name="fit" /></button>
    </div>
    <div v-if="mission && reference" class="float map-legend" aria-label="What the map shows">
      <div><i class="lg-mission"></i><b>Current mission</b> · targets and stations, unsaved edits included</div>
      <div><i class="lg-run"></i><b>Reference run</b> · {{ fmtRunTime(reference.inserted_at) }} · tracks, spacecraft and services</div>
    </div>
    <div class="map-foot">
      <span>{{ scale }}</span><span class="hide-xs">Equirectangular · Earth body-fixed · night side from the run's sun direction</span>
    </div>
    <div v-if="tip" class="tooltip" :style="{ left: `${tip.x + 14}px`, top: `${tip.y + 12}px` }">
      <template v-if="tip.hit.kind === 'asset'">
        <b>{{ tip.hit.id }}</b><span class="mono">{{ fmtLat(tip.hit.lat) }} {{ fmtLon(tip.hit.lon) }} · {{ store.run?.assets.find((a) => a.id === (tip!.hit as { id: string }).id)?.altitude_km }} km</span>
      </template>
      <template v-else-if="tip.hit.kind === 'station'">
        <b>▲ {{ tip.hit.site.site }}</b>
        <span class="mono">{{ fmtLat(tip.hit.site.lat) }} {{ fmtLon(tip.hit.site.lon) }} · {{ tip.hit.site.minElevation }}° mask</span>
        <span v-if="mission" class="hint">Ground station · drag to move · click for coverage</span>
      </template>
      <template v-else-if="tip.hit.kind === 'catalog'">
        <b>{{ tip.hit.site.provider }} {{ tip.hit.site.name }}</b>
        <span class="mono">{{ fmtLat(tip.hit.site.lat) }} {{ fmtLon(tip.hit.site.lon) }}</span>
        <span class="hint">{{ tip.hit.site.state === "picked" ? "Ticked · click to untick" : "Click to tick" }}</span>
      </template>
      <template v-else-if="tip.hit.kind === 'ghost'">
        <b>{{ tip.hit.ghost.target }} · where the open run served it</b>
        <span class="mono">{{ fmtLat(tip.hit.ghost.lat) }} {{ fmtLon(tip.hit.ghost.lon) }} · {{ tip.hit.ghost.reqs.join(", ") }}</span>
        <span class="hint">{{ tip.hit.ghost.to ? "Moved since this run. Run again to plan at the new position." : "No longer in the mission under this name." }}</span>
      </template>
      <template v-else>
        <b>{{ tip.hit.site.site }}</b><span class="mono">{{ fmtLat(tip.hit.site.lat) }} {{ fmtLon(tip.hit.site.lon) }} · {{ tip.hit.site.reqs.join(", ") || "no requests" }}</span>
        <span v-if="tip.hit.site.id" class="hint">Drag to move · click to inspect</span>
      </template>
    </div>
  </section>
</template>

<style scoped>
.map-view {
  position: absolute;
  inset: 0;
}
.hint {
  display: block;
  margin-top: 3px;
  color: var(--fg3);
  font-size: 10.5px;
}
</style>
