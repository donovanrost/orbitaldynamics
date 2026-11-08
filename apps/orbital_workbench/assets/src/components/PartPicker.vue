<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue"
import { store, kindOf, componentById, editAssembly, addPartToDesign, toast } from "../store"
import { api } from "../api"
import PartEffect from "./PartEffect.vue"
import { fmtNum } from "../format"
import type { PartPreview } from "../types"

// Swap one bill-of-materials line, or add a part, showing what each candidate would do to the budgets.
const props = defineProps<{ designId: string; lineId: string | null; kind: string }>()
const emit = defineEmits<{ close: [] }>()
const craft = computed(() => store.spacecraft.find((s) => s.id === props.designId)!)
const line = computed(() => craft.value.assembly?.parts.find((p) => p.id === props.lineId) ?? null)
const kind = ref(props.kind)
const search = ref("")
const previews = ref<Record<string, PartPreview>>({})
const input = ref<HTMLInputElement>()
const base = computed(() => craft.value.compiled!.budgets)
const candidates = computed(() =>
  store.components.filter((c) => c.kind === kind.value && (!search.value || c.name.toLowerCase().includes(search.value.toLowerCase()))),
)
// A choice is previewed first and applied only from the preview.
const chosen = ref<string | null>(null)
const chosenPart = computed(() => (chosen.value ? componentById(chosen.value) ?? null : null))
const partCount = computed(() => craft.value.assembly?.parts.reduce((n, l) => n + l.quantity, 0) ?? 0)
watch(kind, () => (chosen.value = null))
const mainFields = computed(() => (kindOf(kind.value)?.fields ?? []).filter((f) => f.used).slice(0, 3))

async function load() {
  const ids = store.components.filter((c) => c.kind === kind.value).map((c) => c.id)
  try {
    const list = await api.previewParts(props.designId, props.lineId, ids)
    previews.value = Object.fromEntries(list.map((p) => [p.component_id, p]))
  } catch {
    previews.value = {}
  }
}
watch(kind, load)
onMounted(() => {
  load()
  input.value?.focus()
})

const delta = (now: number | undefined, was: number, goodUp: boolean, digits = 1) => {
  if (now == null) return { text: "…", cls: "zero" }
  const d = now - was
  if (Math.abs(d) < 1e-9) return { text: "±0", cls: "zero" }
  return { text: `${d > 0 ? "+" : "−"}${fmtNum(Math.abs(d), digits)}`, cls: (goodUp ? d > 0 : d < 0) ? "up" : "down" }
}

async function choose(id: string) {
  if (line.value) {
    const before = componentById(line.value.component_id)?.name
    const lineId = line.value.id
    const ok = await editAssembly(props.designId, (a) => {
      const target = a.parts.find((p) => p.id === lineId)
      if (target) target.component_id = id
    })
    if (ok) toast(`Swapped ${before} for ${componentById(id)?.name}`)
  } else await addPartToDesign(props.designId, id)
  emit("close")
}
</script>

<template>
  <div class="scrim" @pointerdown.self="emit('close')" @keydown.esc="emit('close')">
    <div class="picker" role="dialog" :aria-label="line ? 'Swap part' : 'Add part'">
      <header>
        <h2>{{ line ? `Swap ${componentById(line.component_id)?.name}` : `Add a part to ${craft.name}` }}</h2>
        <input ref="input" v-model="search" class="search grow" style="margin-left: auto" placeholder="Filter" aria-label="Filter parts" />
        <button class="btn" @click="emit('close')">Close</button>
      </header>
      <div v-if="!line" class="tabs">
        <button v-for="k in store.componentKinds" :key="k.id" class="btab" :aria-selected="k.id === kind" @click="kind = k.id">{{ k.label }}</button>
      </div>
      <div class="body">
        <table>
          <thead>
            <tr>
              <th>Part</th>
              <th v-for="f in mainFields" :key="f.id" style="text-align: right">{{ f.label }} <span style="text-transform: none; letter-spacing: 0">{{ f.unit === "fraction" ? "" : f.unit }}</span></th>
              <th>Δ mass kg</th>
              <th>Δ usable Wh</th>
              <th>Δ solar W</th>
              <th>Coverage</th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="c in candidates" :key="c.id" :class="{ current: line?.component_id === c.id, chosen: chosen === c.id }" @click="chosen = c.id">
              <td class="strong">
                <button class="row-link" :aria-pressed="chosen === c.id" @click.stop="chosen = c.id">{{ c.name }}</button><span :class="['origin', { team: c.origin === 'team' }]">{{ c.origin === "team" ? "team" : "generic" }}</span>
                <span v-if="line?.component_id === c.id" style="color: var(--fg3); font-size: 11px"> current</span>
              </td>
              <td v-for="f in mainFields" :key="f.id" class="mono" style="text-align: right">{{ c.datasheet[f.id]?.value == null ? "—" : fmtNum(c.datasheet[f.id].value, 3) }}</td>
              <td><span :class="['delta', delta(previews[c.id]?.budgets.mass_kg, base.mass_kg, false).cls]">{{ delta(previews[c.id]?.budgets.mass_kg, base.mass_kg, false).text }}</span></td>
              <td><span :class="['delta', delta(previews[c.id]?.budgets.battery_usable_wh, base.battery_usable_wh, true, 0).cls]">{{ delta(previews[c.id]?.budgets.battery_usable_wh, base.battery_usable_wh, true, 0).text }}</span></td>
              <td><span :class="['delta', delta(previews[c.id]?.budgets.solar_peak_w, base.solar_peak_w, true, 0).cls]">{{ delta(previews[c.id]?.budgets.solar_peak_w, base.solar_peak_w, true, 0).text }}</span></td>
              <td>
                <span v-if="!previews[c.id]" class="delta zero">…</span>
                <span v-else-if="previews[c.id].new_issues.some((i) => i.severity !== 'info')" style="color: var(--warn)" :title="previews[c.id].new_issues.map((i) => i.message).join(' ')">⚠ {{ previews[c.id].new_issues.filter((i) => i.severity !== "info").length }}</span>
                <span v-else style="color: var(--ok)">✓</span>
              </td>
            </tr>
            <tr v-if="!candidates.length"><td colspan="8">No parts of this kind{{ search ? " match" : " yet" }}.</td></tr>
          </tbody>
        </table>
      </div>
      <PartEffect
        v-if="chosenPart"
        :title="line ? `Swap ${componentById(line.component_id)?.name} for ${chosenPart.name}` : `Add ${chosenPart.name} to ${craft.name}`"
        :subtitle="`${partCount} parts now`"
        :base="base"
        :preview="previews[chosenPart.id]"
        :apply-label="line ? 'Swap part' : 'Add part'"
        :busy="store.saving"
        @apply="choose(chosenPart.id)"
        @cancel="chosen = null"
      />
      <footer v-else>Deltas are the design's budgets with each part {{ line ? "in place of the current one" : "added" }}, from the same compiler as saving. Choose a part to preview it before applying.</footer>
    </div>
  </div>
</template>
