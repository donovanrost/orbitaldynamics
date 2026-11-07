<script setup lang="ts">
import { ref } from "vue"
import { store } from "../store"
import { clamp } from "../format"

const props = defineProps<{ edge: "left" | "right" | "bottom" }>()
const dragging = ref(false)

function down(e: PointerEvent) {
  e.preventDefault()
  const el = e.currentTarget as HTMLElement
  // Measure against the workspace this splitter lives in; others may be hidden.
  const work = (el.closest(".work, .ws") as HTMLElement).getBoundingClientRect()
  el.setPointerCapture(e.pointerId)
  dragging.value = true
  const move = (ev: PointerEvent) => {
    if (props.edge === "left") store.sizes.left = clamp(ev.clientX - work.left, 180, 440)
    else if (props.edge === "right") store.sizes.right = clamp(work.right - ev.clientX, 240, 520)
    else store.sizes.bottom = clamp(work.bottom - ev.clientY, 120, work.height - 140)
  }
  const up = () => {
    dragging.value = false
    el.removeEventListener("pointermove", move)
    el.removeEventListener("pointerup", up)
  }
  el.addEventListener("pointermove", move)
  el.addEventListener("pointerup", up)
}
</script>

<template>
  <div
    :class="['split', edge === 'bottom' ? 'h' : 'v', { drag: dragging }]"
    role="separator"
    :aria-orientation="edge === 'bottom' ? 'horizontal' : 'vertical'"
    @pointerdown="down"
  />
</template>
