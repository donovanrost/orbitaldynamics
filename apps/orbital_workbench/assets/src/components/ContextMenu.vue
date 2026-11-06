<script setup lang="ts">
import { nextTick, onMounted, onUnmounted, ref } from "vue"
import { store, closeMenu, type MenuItem } from "../store"

const el = ref<HTMLElement>()
const pos = ref({ left: 0, top: 0 })

function choose(item: MenuItem) {
  closeMenu()
  item.run?.()
}
const outside = (e: PointerEvent) => {
  if (!el.value?.contains(e.target as Node)) closeMenu()
}
onMounted(async () => {
  const m = store.menu!
  pos.value = { left: m.x, top: m.y }
  await nextTick()
  const r = el.value!.getBoundingClientRect()
  pos.value = {
    left: Math.max(8, Math.min(m.x, innerWidth - r.width - 8)),
    top: Math.max(8, Math.min(m.y, innerHeight - r.height - 8)),
  }
  el.value!.querySelector("button")?.focus()
  setTimeout(() => document.addEventListener("pointerdown", outside), 0)
})
onUnmounted(() => document.removeEventListener("pointerdown", outside))
</script>

<template>
  <div ref="el" class="menu" role="menu" :style="{ left: `${pos.left}px`, top: `${pos.top}px` }">
    <template v-for="(item, i) in store.menu!.items" :key="i">
      <hr v-if="item.sep" />
      <div v-else-if="item.heading" class="mlabel">{{ item.heading }}</div>
      <button v-else role="menuitem" :disabled="item.disabled" @click="choose(item)">
        {{ item.label }}<kbd v-if="item.kbd">{{ item.kbd }}</kbd>
      </button>
    </template>
  </div>
</template>
