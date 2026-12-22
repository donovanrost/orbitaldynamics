<script setup lang="ts">
import { computed, onMounted, ref, watch } from "vue"
import { api } from "../api"
import Icon from "./Icon.vue"
import { store, kindOf, componentById, editAssembly, addPartToDesign, removeDesignLine, closePartChange, toast } from "../store"
import { detailedPlanning, planningVerdict, totals } from "../design"
import { fmtNum } from "../format"
import type { PartPreview } from "../types"

// Adds, swaps or removes one part, docked beside the design so the budget cards and parts list
// show the result while choosing. Nothing changes until the preview is applied.
const change = computed(() => store.partChange!)
const craft = computed(() => store.spacecraft.find((s) => s.id === change.value.designId)!)
const base = computed(() => craft.value.compiled!.budgets)
const before = computed(() => ({ ready: detailedPlanning(craft.value).ready, wheels: base.value.wheel_count }))
const line = computed(() => craft.value.assembly?.parts.find((p) => p.id === change.value.lineId) ?? null)
const lineName = computed(() => (line.value ? componentById(line.value.component_id)?.name ?? "this part" : ""))

const search = ref("")
const previews = ref<Record<string, PartPreview>>({})
const removal = ref<PartPreview | null>(null)
const candidates = computed(() =>
  store.components.filter((c) => c.kind === change.value.kind && (!search.value || c.name.toLowerCase().includes(search.value.toLowerCase()))),
)
const specFields = computed(() => (kindOf(change.value.kind)?.fields ?? []).filter((f) => f.used).slice(0, 3))
const specs = (id: string) =>
  specFields.value
    .map((f) => {
      const v = componentById(id)?.datasheet[f.id]?.value
      return v == null ? null : `${f.label} ${fmtNum(v, 3)}${f.unit && f.unit !== "fraction" ? ` ${f.unit}` : ""}`
    })
    .filter(Boolean)
    .join(" · ")

async function load() {
  previews.value = {}
  removal.value = null
  const c = change.value
  try {
    if (c.mode === "remove") removal.value = await api.previewRemoval(c.designId, c.lineId!)
    else {
      const ids = store.components.filter((x) => x.kind === c.kind).map((x) => x.id)
      const list = await api.previewParts(c.designId, c.mode === "swap" ? c.lineId : null, ids)
      previews.value = Object.fromEntries(list.map((p) => [p.component_id!, p]))
    }
  } catch {
    // Leave previews pending; choosing still works once they load on retry.
  }
}
onMounted(load)
watch(() => [change.value.kind, change.value.mode, change.value.lineId, craft.value.updated_at], load)

// The chosen option's preview drives the budget cards and parts list in the workspace.
const chosenPreview = computed(() => (change.value.mode === "remove" ? removal.value : change.value.chosen ? previews.value[change.value.chosen] ?? null : null))
watch(chosenPreview, (p) => (store.partPreview = p), { immediate: true })

const choose = (id: string) => (change.value.chosen = change.value.chosen === id ? null : id)
const verdict = (p?: PartPreview | null) =>
  p ? planningVerdict(before.value, { ready: p.detailed_planning?.ready, wheels: p.budgets.wheel_count }) : null
const warnings = (p?: PartPreview | null) => (p?.new_issues ?? []).filter((i) => i.severity !== "info")
const signed = (x: number, digits: number) => (Math.abs(x) < 1e-9 ? "±0" : `${x > 0 ? "+" : "−"}${fmtNum(Math.abs(x), digits)}`)

const title = computed(() =>
  change.value.mode === "remove" ? `Remove ${lineName.value}` : change.value.mode === "swap" ? `Swap ${lineName.value}` : `Add ${kindOf(change.value.kind)?.label.toLowerCase() ?? "part"}`,
)
const chosenName = computed(() => (change.value.chosen ? componentById(change.value.chosen)?.name : null))
const applying = ref(false)
async function apply() {
  const c = change.value
  const p = chosenPreview.value
  if (!p) return
  applying.value = true
  try {
    let ok = false
    if (c.mode === "remove") {
      ok = !!(await removeDesignLine(c.designId, c.lineId!))
      if (ok) toast(`Removed ${lineName.value}`)
    } else if (c.mode === "swap") {
      const was = lineName.value
      ok = !!await editAssembly(c.designId, (a) => {
        const target = a.parts.find((x) => x.id === c.lineId)
        if (target) target.component_id = c.chosen!
      })
      if (ok) toast(`Swapped ${was} for ${chosenName.value}`)
    } else ok = !!(await addPartToDesign(c.designId, c.chosen!, p.placement))
    if (ok) closePartChange()
  } finally {
    applying.value = false
  }
}
</script>

<template>
  <div class="part-panel" role="region" :aria-label="title" @keydown.esc="closePartChange">
    <div class="pane-head">
      <span class="pane-title">{{ title }}</span>
      <button class="tbtn icon" title="Close" aria-label="Close" @click="closePartChange"><Icon name="x" /></button>
    </div>
    <template v-if="change.mode !== 'remove'">
      <div v-if="change.mode === 'add'" class="pp-kinds" role="group" aria-label="Part kind">
        <button
          v-for="k in store.componentKinds"
          :key="k.id"
          class="seg"
          :aria-pressed="k.id === change.kind"
          @click="(change.kind = k.id), (change.chosen = null)"
        >
          {{ k.label }}
        </button>
      </div>
      <div class="pp-filter"><input v-model="search" class="search" placeholder="Filter parts" aria-label="Filter parts" /></div>
      <div class="scroll">
        <ul class="cands">
          <li v-for="c in candidates" :key="c.id" :class="{ chosen: change.chosen === c.id }" @click="choose(c.id)">
            <div class="cand-top">
              <button class="row-link strong" :aria-pressed="change.chosen === c.id" @click.stop="choose(c.id)">{{ c.name }}</button>
              <span :class="['origin', { team: c.origin === 'team' }]">{{ c.origin === "team" ? "team" : "generic" }}</span>
              <span v-if="line?.component_id === c.id" class="cand-current">current</span>
            </div>
            <div v-if="specs(c.id)" class="cand-specs">{{ specs(c.id) }}</div>
            <div v-if="previews[c.id]" class="cand-totals">
              <span v-for="t in totals(previews[c.id].budgets, base).slice(0, 3)" :key="t.key" :class="['tot', t.status]">
                {{ fmtNum(t.value, t.digits) }} {{ t.unit }} <small>{{ signed(t.delta, t.digits) }}</small>
              </span>
            </div>
            <div v-else class="cand-totals"><span class="tot">…</span></div>
            <div class="cand-flags">
              <span v-if="verdict(previews[c.id])" :class="['chg', verdict(previews[c.id])!.tone]">{{ verdict(previews[c.id])!.text }}</span>
              <span v-if="warnings(previews[c.id]).length" class="cand-warn" :title="warnings(previews[c.id]).map((i) => i.message).join(' ')">
                ⚠ {{ warnings(previews[c.id]).length }} new {{ warnings(previews[c.id]).length === 1 ? "warning" : "warnings" }}
              </span>
            </div>
          </li>
          <li v-if="!candidates.length" class="cand-empty">No parts of this kind{{ search ? " match" : " yet" }}.</li>
        </ul>
      </div>
    </template>

    <div v-if="change.mode === 'remove' || chosenPreview" class="pp-apply" aria-live="polite">
      <b>{{ change.mode === "remove" ? `Remove ${lineName}` : change.mode === "swap" ? `Swap in ${chosenName}` : `Add ${chosenName}` }}</b>
      <template v-if="chosenPreview">
        <div class="pp-grid">
          <template v-for="t in totals(chosenPreview.budgets, base)" :key="t.key">
            <span class="k">{{ t.label }}</span>
            <span :class="['v', 'mono', `st-${t.status}`, { changed: Math.abs(t.delta) > 1e-9 }]">{{ fmtNum(t.value - t.delta, t.digits) }} → {{ fmtNum(t.value, t.digits) }} {{ t.unit }}</span>
          </template>
          <span class="k">Detailed planning</span>
          <span :class="['v', chosenPreview.detailed_planning?.ready ? 'st-ready' : 'st-warn']">
            {{ chosenPreview.detailed_planning?.ready ? "Ready" : `Blocked · ${chosenPreview.budgets.wheel_count} wheels installed` }}
          </span>
        </div>
        <p v-if="verdict(chosenPreview)" :class="['pp-verdict', verdict(chosenPreview)!.tone]">{{ verdict(chosenPreview)!.text }}</p>
        <p v-for="(i, n) in warnings(chosenPreview)" :key="n" class="effect-issue">⚠ {{ i.message }}</p>
      </template>
      <p v-else class="sub">Computing the effect…</p>
      <div class="actions">
        <button class="btn primary" :disabled="!chosenPreview || applying" @click="apply">
          {{ change.mode === "remove" ? "Remove part" : change.mode === "swap" ? "Swap part" : "Add part" }}
        </button>
        <button class="btn" @click="change.mode === 'remove' ? closePartChange() : (change.chosen = null)">Cancel</button>
      </div>
    </div>
    <p v-else class="pp-hint">Choose a part to see the design with it: the budget cards and parts list show the result before anything changes.</p>
  </div>
</template>
