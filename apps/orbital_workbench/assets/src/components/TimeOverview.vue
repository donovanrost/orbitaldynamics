<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from "vue"
import Icon from "./Icon.vue"
import { store, timeWindow, setTimeView, zoomTime, fitServices, showMenu } from "../store"
import { alpha, C, paletteVersion, sizeCanvas } from "../draw/canvas"
import { GUTTER } from "../draw/timeline"
import { executed } from "../domain"
import { clamp, fmtClock } from "../format"

// The whole run in a thin strip, with a box marking what the charts below show.
const canvas = ref<HTMLCanvasElement>()
const PAD = 16
let frame = 0
const zoomed = computed(() => store.timeView != null)
const shown = computed(() => {
  const v = timeWindow()
  return `${fmtClock(v.start)}–${fmtClock(v.end)}`
})

function draw() {
  frame = 0
  const cv = canvas.value
  const run = store.run
  if (!cv || !run) return
  const [w, h, g] = sizeCanvas(cv)
  const total = run.duration_s
  const x = (s: number) => ((s - 0) / total) * (w - PAD)
  g.clearRect(0, 0, w, h)
  g.fillStyle = C["--line-soft"]
  g.fillRect(0, h / 2 - 1, w - PAD, 2)
  const stage = run.stages[store.stage]
  if (stage) {
    g.fillStyle = alpha(C["--fg3"], 0.5)
    for (const o of stage.opps) g.fillRect(x(o.start - run.epoch_s), h / 2 - 3, Math.max(1, x(o.end - o.start)), 6)
    g.fillStyle = C["--fg3"]
    for (const a of executed(run, store.stage)) g.fillRect(x(a.start - run.epoch_s), h / 2 - 5, Math.max(2, x(a.end - a.start)), 10)
    g.fillStyle = store.timelineStyle.service === "sun" ? C["--sun"] : C["--fg"]
    for (const a of stage.activities) g.fillRect(x(a.start - run.epoch_s), h / 2 - 5, Math.max(2, x(a.end - a.start)), 10)
  }
  const v = timeWindow()
  if (zoomed.value) {
    g.fillStyle = alpha(C["--panel"], 0.55)
    g.fillRect(0, 0, x(v.start), h)
    g.fillRect(x(v.end), 0, w - PAD - x(v.end), h)
    g.strokeStyle = C["--focus"]
    g.lineWidth = 1.5
    g.strokeRect(x(v.start) + 0.75, 1.75, Math.max(3, x(v.end) - x(v.start)) - 1.5, h - 3.5)
    g.lineWidth = 1
  }
  g.fillStyle = C["--fg"]
  g.fillRect(Math.round(x(store.t)), 2, 1, h - 4)
}
const redraw = () => (frame ||= requestAnimationFrame(draw))

// Temporary: lets us compare timeline encodings on real runs before settling on one.
const SERVICE_STYLES = [
  { v: "sun", label: "Amber (matches map beams)" },
  { v: "asset", label: "Spacecraft colour" },
  { v: "asset-edge", label: "Spacecraft colour, edged" },
  { v: "neutral", label: "Neutral" },
] as const
const WINDOW_STYLES = [
  { v: "fill", label: "Filled" },
  { v: "faint", label: "Faint fill" },
  { v: "outline", label: "Outline" },
] as const
// Event layers come from the run's catalog, so new detectors appear here without code changes.
function eventsMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  const types = store.run?.event_types ?? []
  showMenu(r.left, r.bottom + 4, [
    { heading: "Event layers" },
    ...(types.length
      ? types.map((t) => ({
          label: `${store.hiddenEvents[t.id] ? "   " : "✓ "}${t.label}${t.status === "complete" ? ` (${t.count})` : " · failed"}`,
          disabled: t.status !== "complete",
          run: () => (store.hiddenEvents[t.id] = !store.hiddenEvents[t.id]),
        }))
      : [{ label: "   None in this run", disabled: true }]),
  ])
}

const SORTS = [
  { v: "status", label: "Unscheduled first" },
  { v: "window", label: "By window start" },
  { v: "id", label: "By name" },
] as const
const rowsLabel = computed(() => (store.timelineRows.mode === "assets" ? "Spacecraft" : "Requests"))
function rowsMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  const mark = (on: boolean) => (on ? "✓ " : "   ")
  showMenu(r.left, r.bottom + 4, [
    { heading: "Rows" },
    { label: `${mark(store.timelineRows.mode === "assets")}One per spacecraft`, run: () => (store.timelineRows.mode = "assets") },
    { label: `${mark(store.timelineRows.mode === "requests")}One per request`, run: () => (store.timelineRows.mode = "requests") },
    { sep: true },
    { heading: "Order requests" },
    ...SORTS.map((o) => ({ label: mark(store.timelineRows.sort === o.v) + o.label, disabled: store.timelineRows.mode !== "requests", run: () => (store.timelineRows.sort = o.v) })),
  ])
}

function styleMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  const mark = (on: boolean) => (on ? "✓ " : "   ")
  showMenu(r.left, r.bottom + 4, [
    { heading: "Service colour" },
    ...SERVICE_STYLES.map((o) => ({ label: mark(store.timelineStyle.service === o.v) + o.label, run: () => (store.timelineStyle.service = o.v) })),
    { sep: true },
    { heading: "Opportunity window" },
    ...WINDOW_STYLES.map((o) => ({ label: mark(store.timelineStyle.window === o.v) + o.label, run: () => (store.timelineStyle.window = o.v) })),
  ])
}
watch(() => [store.run, store.stage, store.t, store.timeView, store.timelineStyle.service, paletteVersion.value], redraw)

let drag: { x: number; start: number; span: number } | null = null
const toTime = (e: PointerEvent) => {
  const r = canvas.value!.getBoundingClientRect()
  return clamp(((e.clientX - r.left) / (r.width - PAD)) * (store.run?.duration_s ?? 0), 0, store.run?.duration_s ?? 0)
}
function down(e: PointerEvent) {
  const v = timeWindow()
  const span = v.end - v.start
  const t = toTime(e)
  // Clicking outside the box recentres on that time; then the box drags.
  if (t < v.start || t > v.end) setTimeView(t - span / 2, t + span / 2)
  canvas.value!.setPointerCapture(e.pointerId)
  drag = { x: e.clientX, start: timeWindow().start, span }
}
function move(e: PointerEvent) {
  if (!drag || !store.run) return
  const r = canvas.value!.getBoundingClientRect()
  const dt = ((e.clientX - drag.x) / (r.width - PAD)) * store.run.duration_s
  setTimeView(drag.start + dt, drag.start + dt + drag.span)
}

let ro: ResizeObserver
onMounted(() => {
  ro = new ResizeObserver(redraw)
  ro.observe(canvas.value!)
  redraw()
})
onUnmounted(() => ro.disconnect())
</script>

<template>
  <div class="overview">
    <div class="overview-tools" :style="{ minWidth: `${GUTTER}px` }">
      <button class="tbtn icon" title="Zoom time out" @click="zoomTime(1 / 1.6)"><Icon name="minus" /></button>
      <button class="tbtn icon" title="Zoom time in" @click="zoomTime(1.6)"><Icon name="plus" /></button>
      <button class="tbtn icon" title="Fit opportunities and services" @click="fitServices"><Icon name="fit" /></button>
      <button class="tbtn icon" title="Event layers" aria-haspopup="menu" @click="eventsMenu"><Icon name="layers" /></button>
      <button class="tbtn icon" title="Timeline style (experimental)" aria-haspopup="menu" @click="styleMenu"><Icon name="theme" /></button>
    </div>
    <canvas
      ref="canvas"
      class="overview-strip"
      role="img"
      aria-label="Whole run overview; drag the box to move the visible range"
      :style="{ cursor: zoomed ? 'grab' : 'pointer' }"
      @pointerdown="down"
      @pointermove="move"
      @pointerup="drag = null"
      @dblclick="store.timeView = null"
    ></canvas>
    <button class="tbtn rows-btn" aria-haspopup="menu" title="Timeline rows" @click="rowsMenu">{{ rowsLabel }}<Icon name="chev" /></button>
    <span class="overview-range mono" :title="zoomed ? 'Double-click the strip to show the whole run' : ''">
      <template v-if="zoomed">{{ shown }} <button class="link" @click="store.timeView = null">Show all</button></template>
      <template v-else>Whole run · ⌘/Ctrl + scroll to zoom</template>
    </span>
  </div>
</template>
