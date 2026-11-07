<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from "vue"
import Icon from "./Icon.vue"
import { store, select, showMenu } from "../store"
import { LAYER_LABELS, mapControls } from "../commands"
import { MapView, type MapHit } from "../draw/map"
import { paletteVersion, sizeCanvas } from "../draw/canvas"
import { trackAt } from "../domain"
import { clamp, fmtLat, fmtLon, wrap } from "../format"
import { cursor } from "./cursor"

const canvas = ref<HTMLCanvasElement>()
const view = new MapView()
const tip = ref<{ x: number; y: number; hit: MapHit } | null>(null)
const scale = ref("")
let frame = 0
let fitted: string | null = null
const scene = () => ({ run: store.run, stage: store.stage, t: store.t, sel: store.sel, layers: store.layers, track: store.track, hiddenEvents: store.hiddenEvents })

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
  const key = `${store.run?.id ?? "none"}:${store.run?.tracks.length ?? 0}`
  if (fitted !== key && w > 1) {
    view.w = w
    view.h = h
    view.fit(store.run, w, h)
    fitted = key
  }
  view.draw(g, w, h, scene())
  scale.value = `${Math.round((111.195 / view.k) * 100).toLocaleString()} km / 100 px at the equator`
}
const redraw = () => (frame ||= requestAnimationFrame(draw))

watch(() => [store.run, store.run?.status, store.stage, store.t, store.sel, store.view, paletteVersion.value], redraw)
watch(() => [store.layers, store.track, store.hiddenEvents], redraw, { deep: true })

function fit() {
  const cv = canvas.value
  if (!cv) return
  const r = cv.getBoundingClientRect()
  view.fit(store.run, r.width, r.height)
  redraw()
}
function focus() {
  store.view = "map"
  const run = store.run
  if (!run) return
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

let drag: { x: number; y: number; lon: number; lat: number; moved: boolean } | null = null
const local = (e: PointerEvent | WheelEvent) => {
  const r = canvas.value!.getBoundingClientRect()
  return [e.clientX - r.left, e.clientY - r.top] as const
}
function down(e: PointerEvent) {
  drag = { x: e.clientX, y: e.clientY, lon: view.lon, lat: view.lat, moved: false }
  canvas.value!.setPointerCapture(e.pointerId)
}
function move(e: PointerEvent) {
  const [x, y] = local(e)
  if (drag) {
    const dx = e.clientX - drag.x
    const dy = e.clientY - drag.y
    if (Math.abs(dx) + Math.abs(dy) > 3) drag.moved = true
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
  if (drag && !drag.moved) {
    const [x, y] = local(e)
    const hit = view.hit(scene(), x, y)
    if (hit?.kind === "asset") select({ kind: "asset", id: hit.id })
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

let ro: ResizeObserver
onMounted(() => {
  mapControls.fit = fit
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
      :class="{ panning: drag?.moved }"
      :style="{ cursor: tip ? 'pointer' : undefined }"
      role="img"
      aria-label="Ground tracks, targets and spacecraft at the playhead time"
      @pointerdown="down"
      @pointermove="move"
      @pointerup="up"
      @pointerleave="leave"
      @wheel="wheel"
      @dblclick="fit"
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
      <button v-if="store.layers.tracks" class="chip track-chip" aria-haspopup="menu" title="How much of each ground track to show" @click="trackMenu">
        <svg class="i" aria-hidden="true"><use href="#i-chev" /></svg>{{ trackLabel }}
      </button>
    </div>
    <div class="float zoom">
      <button title="Zoom in" @click="zoom(1.4)"><Icon name="plus" /></button>
      <button title="Zoom out" @click="zoom(1 / 1.4)"><Icon name="minus" /></button>
      <button title="Fit to mission (double-click)" @click="fit"><Icon name="fit" /></button>
    </div>
    <div class="map-foot">
      <span>{{ scale }}</span><span class="hide-xs">Equirectangular · Earth body-fixed · night side from the run's sun direction</span>
    </div>
    <div v-if="tip" class="tooltip" :style="{ left: `${tip.x + 14}px`, top: `${tip.y + 12}px` }">
      <template v-if="tip.hit.kind === 'asset'">
        <b>{{ tip.hit.id }}</b><span class="mono">{{ fmtLat(tip.hit.lat) }} {{ fmtLon(tip.hit.lon) }} · {{ store.run?.assets.find((a) => a.id === (tip!.hit as { id: string }).id)?.altitude_km }} km</span>
      </template>
      <template v-else>
        <b>{{ tip.hit.site.site }}</b><span class="mono">{{ fmtLat(tip.hit.site.lat) }} {{ fmtLon(tip.hit.site.lon) }} · {{ tip.hit.site.reqs.join(", ") }}</span>
      </template>
    </div>
  </section>
</template>

<style scoped>
.map-view {
  position: absolute;
  inset: 0;
}
</style>
