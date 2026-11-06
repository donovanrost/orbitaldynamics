<script setup lang="ts">
import { computed, nextTick, onMounted, ref, watch } from "vue"
import { store } from "../store"
import { commands } from "../commands"
import { clamp } from "../format"

const q = ref("")
const active = ref(0)
const input = ref<HTMLInputElement>()
const list = ref<HTMLElement>()
const all = commands()
const matches = computed(() => {
  const words = q.value.toLowerCase().split(/\s+/).filter(Boolean)
  return all.filter((c) => words.every((w) => `${c.group} ${c.label}`.toLowerCase().includes(w)))
})
watch(q, () => (active.value = 0))
watch(active, async () => {
  await nextTick()
  list.value?.querySelector(".act")?.scrollIntoView({ block: "nearest" })
})

const close = () => (store.palette = false)
function go(i: number) {
  const c = matches.value[i]
  close()
  c?.run()
}
function key(e: KeyboardEvent) {
  if (e.key === "ArrowDown") (active.value = clamp(active.value + 1, 0, matches.value.length - 1)), e.preventDefault()
  else if (e.key === "ArrowUp") (active.value = clamp(active.value - 1, 0, matches.value.length - 1)), e.preventDefault()
  else if (e.key === "Enter") go(active.value)
  else if (e.key === "Escape") close()
}
onMounted(() => input.value?.focus())
</script>

<template>
  <div class="palette-scrim" @pointerdown.self="close">
    <div class="palette" role="dialog" aria-label="Command palette">
      <input ref="input" v-model="q" placeholder="Search commands, spacecraft, requests, runs…" autocomplete="off" aria-label="Search commands" @keydown="key" />
      <ul ref="list" role="listbox">
        <li
          v-for="(c, i) in matches"
          :key="c.group + c.label"
          :class="{ act: i === active }"
          role="option"
          :aria-selected="i === active"
          @click="go(i)"
          @pointermove="active = i"
        >
          <span class="grp">{{ c.group }}</span>{{ c.label }}<kbd v-if="c.kbd">{{ c.kbd }}</kbd>
        </li>
        <div v-if="!matches.length" class="empty">No matching commands</div>
      </ul>
    </div>
  </div>
</template>
