<script setup lang="ts">
import { onMounted, onUnmounted, ref, watch } from "vue"
import { store, select, setTime } from "../store"
import { paletteVersion, sizeCanvas } from "../draw/canvas"
import { Timeline, drawBattery, GUTTER, type TimeAxis } from "../draw/timeline"

const props = defineProps<{ kind: "timeline" | "battery" }>()
const canvas = ref<HTMLCanvasElement>()
const timeline = new Timeline()
let axis: TimeAxis | null = null
let frame = 0

function draw() {
  frame = 0
  const cv = canvas.value
  const run = store.run
  if (!cv || !run) return
  const [w, h, g] = sizeCanvas(cv)
  if (props.kind === "timeline") {
    timeline.draw(g, w, h, run, store.stage, store.t, store.sel)
    axis = timeline.axis
  } else axis = drawBattery(g, w, h, run, store.stage, store.t, store.sel)
}
const redraw = () => (frame ||= requestAnimationFrame(draw))
watch(() => [store.run, store.stage, store.t, store.sel, paletteVersion.value], redraw)

let scrubbing = false
const local = (e: PointerEvent) => {
  const r = canvas.value!.getBoundingClientRect()
  return [e.clientX - r.left, e.clientY - r.top] as const
}
function down(e: PointerEvent) {
  const [x, y] = local(e)
  if (props.kind === "timeline" && store.run) {
    const hit = timeline.hit(store.run, store.stage, store.sel, x, y)
    if (hit && "req" in hit) return select({ kind: "request", id: hit.req })
    if (hit && "asset" in hit) return select({ kind: "asset", id: hit.asset })
  }
  if (x > GUTTER && axis) {
    scrubbing = true
    canvas.value!.setPointerCapture(e.pointerId)
    setTime(axis.t(x))
  }
}
function move(e: PointerEvent) {
  const [x, y] = local(e)
  if (scrubbing && axis) return setTime(axis.t(x))
  if (props.kind === "timeline" && store.run)
    canvas.value!.style.cursor = timeline.hit(store.run, store.stage, store.sel, x, y) ? "pointer" : x > GUTTER ? "col-resize" : ""
  else canvas.value!.style.cursor = x > GUTTER ? "col-resize" : ""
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
  <section>
    <canvas
      ref="canvas"
      role="img"
      :aria-label="kind === 'timeline' ? 'Plan timeline: request windows, opportunities, scheduled and executed services per spacecraft' : 'Modeled battery energy per spacecraft'"
      @pointerdown="down"
      @pointermove="move"
      @pointerup="scrubbing = false"
    ></canvas>
  </section>
</template>
