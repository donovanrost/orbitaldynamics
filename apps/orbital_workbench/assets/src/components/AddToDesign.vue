<script setup lang="ts">
import { computed, onMounted, ref } from "vue"
import { api } from "../api"
import PartEffect from "./PartEffect.vue"
import { store, componentById, addPartToDesign, designUsers, setWorkspace } from "../store"
import { fmtNum } from "../format"
import type { PartPreview, Spacecraft } from "../types"

// Choose which parts-built design a catalog part goes into, seeing what it would do to each.
const props = defineProps<{ componentId: string }>()
const emit = defineEmits<{ close: [] }>()
const part = computed(() => componentById(props.componentId))
const designs = computed(() => store.spacecraft.filter((d) => d.assembly && d.compiled))
const previews = ref<Record<string, PartPreview>>({})
const chosen = ref<string | null>(null)
const chosenDesign = computed(() => designs.value.find((d) => d.id === chosen.value) ?? null)

onMounted(() =>
  designs.value.forEach(async (d) => {
    try {
      const [p] = await api.previewParts(d.id, null, [props.componentId])
      if (p) previews.value = { ...previews.value, [d.id]: p }
    } catch {
      // Leave this design's preview pending; the rest still load.
    }
  }),
)

const parts = (d: Spacecraft) => d.assembly!.parts.reduce((n, l) => n + l.quantity, 0)
const users = (d: Spacecraft) => designUsers(d.id).map((s) => s.name)
const describe = (d: Spacecraft) => {
  const u = users(d)
  return `${parts(d)} ${parts(d) === 1 ? "part" : "parts"} · ${u.length ? `used by ${u.join(", ")}` : "not used by a mission"}`
}
const delta = (d: Spacecraft, key: "mass_kg" | "battery_usable_wh" | "solar_peak_w", digits: number) => {
  const p = previews.value[d.id]
  if (!p) return "…"
  const x = p.budgets[key] - d.compiled!.budgets[key]
  return Math.abs(x) < 1e-9 ? "±0" : `${x > 0 ? "+" : "−"}${fmtNum(Math.abs(x), digits)}`
}
const warnings = (d: Spacecraft) => previews.value[d.id]?.new_issues.filter((i) => i.severity !== "info").length ?? null

async function apply() {
  const d = chosenDesign.value
  if (!d) return
  if (await addPartToDesign(d.id, props.componentId)) {
    store.designId = d.id
    setWorkspace("spacecraft")
    emit("close")
  }
}
</script>

<template>
  <div class="scrim" @pointerdown.self="emit('close')" @keydown.esc="emit('close')">
    <div class="picker" role="dialog" :aria-label="`Add ${part?.name} to a design`">
      <header>
        <h2>Add {{ part?.name }} to a design</h2>
        <button class="btn" style="margin-left: auto" @click="emit('close')">Close</button>
      </header>
      <div class="body">
        <table>
          <thead>
            <tr><th>Design</th><th>Δ mass kg</th><th>Δ usable Wh</th><th>Δ solar W</th><th>Coverage</th></tr>
          </thead>
          <tbody>
            <tr v-for="d in designs" :key="d.id" :class="{ chosen: chosen === d.id }" @click="chosen = d.id">
              <td>
                <button class="row-link strong" :aria-pressed="chosen === d.id" @click.stop="chosen = d.id">{{ d.name }}</button>
                <div class="design-sub">{{ describe(d) }}</div>
              </td>
              <td class="mono">{{ delta(d, "mass_kg", 2) }}</td>
              <td class="mono">{{ delta(d, "battery_usable_wh", 0) }}</td>
              <td class="mono">{{ delta(d, "solar_peak_w", 0) }}</td>
              <td>
                <span v-if="warnings(d) == null" class="delta zero">…</span>
                <span v-else-if="warnings(d)" style="color: var(--warn)">⚠ {{ warnings(d) }}</span>
                <span v-else style="color: var(--ok)">✓</span>
              </td>
            </tr>
            <tr v-if="!designs.length"><td colspan="5">No designs are built from parts yet. Build one from parts in the Spacecraft workspace.</td></tr>
          </tbody>
        </table>
      </div>
      <PartEffect
        v-if="chosenDesign"
        :title="`Add ${part?.name} to ${chosenDesign.name}`"
        :subtitle="describe(chosenDesign)"
        :base="chosenDesign.compiled!.budgets"
        :preview="previews[chosenDesign.id]"
        apply-label="Add part"
        :busy="store.saving"
        @apply="apply"
        @cancel="chosen = null"
      />
      <footer v-else>Each design's budgets with this part added, from the same compiler as saving. Choose a design to preview it before adding.</footer>
    </div>
  </div>
</template>
