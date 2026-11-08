<script setup lang="ts">
import { computed } from "vue"
import { store, componentById, designUsers, openPartChange } from "../store"
import type { Spacecraft } from "../types"

// Which parts-built design a catalog part goes into. The effect is previewed on the design itself.
const props = defineProps<{ componentId: string }>()
const emit = defineEmits<{ close: [] }>()
const part = computed(() => componentById(props.componentId))
const designs = computed(() => store.spacecraft.filter((d) => d.assembly && d.compiled))

const parts = (d: Spacecraft) => d.assembly!.parts.reduce((n, l) => n + l.quantity, 0)
const describe = (d: Spacecraft) => {
  const u = designUsers(d.id).map((s) => s.name)
  return `${parts(d)} ${parts(d) === 1 ? "part" : "parts"} · ${u.length ? `used by ${u.join(", ")}` : "not used by a mission"}`
}
function open(d: Spacecraft) {
  if (!part.value) return
  openPartChange({ designId: d.id, mode: "add", lineId: null, kind: part.value.kind, chosen: part.value.id })
  emit("close")
}
</script>

<template>
  <div class="scrim" @pointerdown.self="emit('close')" @keydown.esc="emit('close')">
    <div class="picker narrow" role="dialog" :aria-label="`Add ${part?.name} to a design`">
      <header>
        <h2>Add {{ part?.name }} to a design</h2>
        <button class="btn" style="margin-left: auto" @click="emit('close')">Close</button>
      </header>
      <div class="body">
        <ul class="design-list">
          <li v-for="d in designs" :key="d.id">
            <button class="design-pick" @click="open(d)">
              <span class="strong">{{ d.name }}</span>
              <span class="design-sub">{{ describe(d) }}</span>
            </button>
          </li>
          <li v-if="!designs.length" class="design-sub">No designs are built from parts yet. Build one from parts in the Spacecraft workspace.</li>
        </ul>
      </div>
      <footer>Opens the design with this part chosen, so its budgets and planning readiness show the result before you add it.</footer>
    </div>
  </div>
</template>
