<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from "vue"
import { store, select, setTime, timeWindow, setTimeView, zoomTime, panTime } from "../store"
import { paletteVersion, sizeCanvas } from "../draw/canvas"
import { Timeline, drawBattery, layoutTimeline, GUTTER, AXIS_H, type TimeAxis, type TimelineItem } from "../draw/timeline"
import { blockersAt, requestState, statusLabel } from "../domain"
import { describeEvent } from "../events"
import { checkName, clamp, fmtCheck, fmtT, fmtNum, humanize } from "../format"
import TimeOverview from "./TimeOverview.vue"

const props = defineProps<{ kind: "timeline" | "battery" }>()
const canvas = ref<HTMLCanvasElement>()
const timeline = new Timeline()
// The timeline is as tall as its rows need; the pane scrolls when that exceeds the panel.
const minHeight = computed(() =>
  props.kind === "timeline" && store.run?.stages.length
    ? `${layoutTimeline(store.run, store.stage, store.expandedRows, store.hiddenEvents, store.timelineRows).height}px`
    : "0px",
)
let axis: TimeAxis | null = null
let frame = 0

function draw() {
  frame = 0
  const cv = canvas.value
  const run = store.run
  if (!cv || !run) return
  const [w, h, g] = sizeCanvas(cv)
  const view = timeWindow()
  if (props.kind === "timeline") {
    timeline.draw(g, w, h, run, store.stage, store.t, store.sel, view, store.expandedRows, store.timelineStyle, store.hiddenEvents, store.timelineRows)
    axis = timeline.axis
  } else axis = drawBattery(g, w, h, run, store.stage, store.t, store.sel, view)
}
const redraw = () => (frame ||= requestAnimationFrame(draw))
watch(() => [store.run, store.stage, store.t, store.sel, store.timeView, paletteVersion.value], redraw)
watch(() => [store.expandedRows, store.timelineStyle, store.hiddenEvents, store.timelineRows], redraw, { deep: true })

// ---------- popover ----------

const tip = ref<{ x: number; y: number; item: TimelineItem } | null>(null)
const tipText = computed(() => {
  const run = store.run
  const it = tip.value?.item
  if (!run || !it || it.kind === "row") return null
  const rel = (abs: number) => fmtT(abs - run.epoch_s)
  const when = (a: number, b: number) => `${rel(a)} – ${rel(b)} · ${fmtNum(b - a)} s`
  const target = (id: string) => run.requests.find((r) => r.id === id)?.target ?? ""
  switch (it.kind) {
    case "service": {
      const st = requestState(run, store.stage, it.req)
      return { title: it.req, lines: [`${it.done ? "Executed" : "Planned"} service · ${it.asset}`, when(it.start, it.end), `${target(it.req)} · ${statusLabel(st.status).toLowerCase()}`] }
    }
    case "opportunity": {
      const st = requestState(run, store.stage, it.req)
      const elsewhere = st.act ? `Served by ${st.act.asset === it.asset ? "this spacecraft in another window" : st.act.asset}` : statusLabel(st.status)
      return { title: it.req, lines: [`Opportunity · ${it.asset}`, when(it.start, it.end), `${target(it.req)} · ${it.used ? "service scheduled in this window" : `window unused · ${elsewhere.toLowerCase()}`}`] }
    }
    case "density":
      return {
        title: `${it.count} overlapping ${it.count === 1 ? "window" : "windows"}`,
        lines: [`${it.subject} · ${when(it.start, it.end)}`, `${it.total} windows in ${it.lanes} lanes · click the row name to expand`],
      }
    case "event": {
      const base = describeEvent(run, it.type, it.event)
      // In a request row, say what blocked this spacecraft at the hovered moment.
      const analysis = it.request && it.event.asset ? run.stages[store.stage]?.analyses.find((a) => a.req === it.request && a.asset === it.event.asset) : null
      const here = analysis && axis ? blockersAt(analysis, run.epoch_s + axis.t(tip.value!.x)) : null
      if (!here) return base
      const verdict = here.blockers.length
        ? `At ${rel(here.t)} blocked by: ${here.blockers.map((b) => `${checkName(b.id).toLowerCase()} (${fmtCheck(b)})`).join("; ")}`
        : `At ${rel(here.t)} every check passed`
      return { title: base.title, lines: [...base.lines.slice(0, -1), verdict, base.lines[base.lines.length - 1]] }
    }
    case "orbit":
      return { title: `Orbit ${it.n} · ${it.asset}`, lines: [when(it.start, it.end), "Orbits start at each northbound equator crossing"] }
    case "outage":
      return { title: humanize(it.id), lines: [`Outage · ${it.asset} · ${it.scope.join(", ")} unavailable`, when(it.start, it.end)] }
    case "window": {
      const head = it.ids.slice(0, 6).join(", ") + (it.ids.length > 6 ? ` +${it.ids.length - 6} more` : "")
      const served = it.ids.filter((id) => ["scheduled", "completed"].includes(requestState(run, store.stage, id).status)).length
      return { title: it.ids.length > 1 ? `${it.ids.length} requests` : it.ids[0], lines: [`Request window · ${when(it.start, it.end)}`, `${served} of ${it.ids.length} served`, head] }
    }
  }
})

// The bar under the pointer moves when the range changes, so the popover would be stale.
watch(() => [store.timeView, store.stage, store.run], () => (tip.value = null))

// ---------- gestures ----------

type Drag = { mode: "scrub" } | { mode: "pan"; x: number; start: number; end: number }
let drag: Drag | null = null
const local = (e: PointerEvent | WheelEvent) => {
  const r = canvas.value!.getBoundingClientRect()
  return [e.clientX - r.left, e.clientY - r.top] as const
}

function down(e: PointerEvent) {
  const [x, y] = local(e)
  canvas.value!.setPointerCapture(e.pointerId)
  if (y < AXIS_H && x > GUTTER) {
    const v = timeWindow()
    drag = { mode: "pan", x: e.clientX, start: v.start, end: v.end }
    return
  }
  const item = props.kind === "timeline" ? timeline.itemAt(x, y) : null
  if (item?.kind === "service" || item?.kind === "opportunity") return select({ kind: "request", id: item.req })
  if (item?.kind === "row" && item.collapsible) {
    const key = item.row === "asset" ? item.id : `req:${item.id}`
    store.expandedRows[key] = !store.expandedRows[key]
  }
  if (item?.kind === "row" || item?.kind === "density") {
    const id = item.kind === "row" ? item.id : item.subject
    return select(item.row === "asset" ? { kind: "asset", id } : { kind: "request", id })
  }
  if (item?.kind === "outage") return select({ kind: "asset", id: item.asset })
  if (item?.kind === "window") {
    const cur = store.sel.kind === "request" ? item.ids.indexOf(store.sel.id) : -1
    return select({ kind: "request", id: item.ids[(cur + 1) % item.ids.length] })
  }
  if (x > GUTTER && axis) {
    drag = { mode: "scrub" }
    setTime(axis.t(x))
  }
}

function move(e: PointerEvent) {
  const [x, y] = local(e)
  if (drag?.mode === "scrub" && axis) return setTime(axis.t(x))
  if (drag?.mode === "pan" && axis) {
    const dt = -((e.clientX - drag.x) / axis.px) * (drag.end - drag.start)
    return setTimeView(drag.start + dt, drag.end + dt)
  }
  const item = props.kind === "timeline" ? timeline.itemAt(x, y) : null
  tip.value = item && item.kind !== "row" ? { x, y, item } : null
  canvas.value!.style.cursor = y < AXIS_H && x > GUTTER ? "grab" : item ? "pointer" : x > GUTTER ? "col-resize" : ""
}

function up() {
  drag = null
}

// Plain scrolling keeps scrolling the rows; modified scrolling zooms or pans time.
function wheel(e: WheelEvent) {
  if (!axis) return
  const [x] = local(e)
  if (e.ctrlKey || e.metaKey) {
    e.preventDefault()
    zoomTime(Math.exp(-clamp(e.deltaY, -60, 60) * 0.01), x > GUTTER ? axis.t(x) : undefined)
  } else if (e.shiftKey || Math.abs(e.deltaX) > Math.abs(e.deltaY)) {
    e.preventDefault()
    panTime((e.deltaX || e.deltaY) * axis.secondsPerPx)
  }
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
  <section class="time-pane">
    <TimeOverview />
    <div class="time-rows" @scroll="tip = null">
      <div class="time-surface" :style="{ minHeight }">
        <canvas
          ref="canvas"
          role="img"
          :aria-label="kind === 'timeline' ? 'Plan timeline: request windows, opportunities, scheduled and executed services per spacecraft' : 'Modeled battery energy per spacecraft'"
          @pointerdown="down"
          @pointermove="move"
          @pointerup="up"
          @pointerleave="tip = null"
          @wheel="wheel"
          @dblclick.self="store.timeView = null"
        ></canvas>
        <div v-if="tip && tipText" class="tooltip time-tip" :style="{ left: `${tip.x + 14}px`, top: `${tip.y + 14}px` }">
          <b>{{ tipText.title }}</b>
          <span v-for="(l, i) in tipText.lines" :key="i" class="mono">{{ l }}</span>
        </div>
      </div>
    </div>
  </section>
</template>
