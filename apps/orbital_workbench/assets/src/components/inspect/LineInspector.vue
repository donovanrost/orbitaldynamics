<script setup lang="ts">
import { ref, computed } from "vue"
import { api } from "../../api"
import Section from "../Section.vue"
import { store, kindOf, componentById, editAssembly, select, refreshCatalog } from "../../store"
import { fmtNum } from "../../format"

const props = defineProps<{ designId: string; lineId: string }>()
const emit = defineEmits<{ swap: [] }>()
const craft = computed(() => store.spacecraft.find((s) => s.id === props.designId)!)
const line = computed(() => craft.value.assembly!.parts.find((p) => p.id === props.lineId)!)
const c = computed(() => componentById(line.value.component_id))
const kind = computed(() => (c.value ? kindOf(c.value.kind) : undefined))
const placementKey = computed(() => Object.keys(kind.value?.default_placement ?? {})[0])
const AXES: Record<string, number[]> = { "+X": [1, 0, 0], "−X": [-1, 0, 0], "+Y": [0, 1, 0], "−Y": [0, -1, 0], "+Z": [0, 0, 1], "−Z": [0, 0, -1] }
const current = computed(() => line.value.placement?.[placementKey.value!] ?? null)
const isAxis = (v: number[]) => !!current.value && v.every((x, i) => Math.abs(x - current.value![i]) < 1e-9)

const setQty = (d: number) =>
  editAssembly(props.designId, (a) => {
    const p = a.parts.find((x) => x.id === props.lineId)
    if (p) p.quantity = Math.max(1, Math.min(32, p.quantity + d))
  })
const setAxis = (v: number[]) =>
  editAssembly(props.designId, (a) => {
    const p = a.parts.find((x) => x.id === props.lineId)
    if (p && placementKey.value) p.placement = { ...(p.placement ?? {}), [placementKey.value]: v }
  })
const remove = () =>
  editAssembly(props.designId, (a) => {
    a.parts = a.parts.filter((x) => x.id !== props.lineId)
  }).then((ok) => ok && (store.designLine = null))
const mass = ref<number>()
const error = ref("")
async function allocate() {
  if (!c.value || !mass.value) return
  try {
    await api.allocateMass(props.designId, c.value.id, mass.value)
    await refreshCatalog()
  } catch (e) { error.value = String(e) }
}
</script>

<template>
  <div class="insp-head">
    <div class="kind">{{ kind?.group }} · {{ kind?.label }}</div>
    <h2>{{ c?.name ?? "Missing part" }}</h2>
    <div class="actions">
      <button class="btn primary" @click="emit('swap')">Swap…</button>
      <button v-if="c" class="btn" @click="select({ kind: 'component', id: c.id })">Open in catalog</button>
      <button class="btn" @click="remove">Remove</button>
    </div>
  </div>
  <Section title="In this design">
    <div class="props">
      <div class="k">Quantity</div>
      <div class="stepper">
        <button aria-label="One fewer" @click="setQty(-1)">−</button><span>{{ line.quantity }}</span><button aria-label="One more" @click="setQty(1)">+</button>
      </div>
      <template v-if="placementKey">
        <div class="k full" style="margin-top: 6px">{{ placementKey === "axis" ? "Spin axis" : "Facing" }} (body frame)</div>
        <div class="axisbtns">
          <button v-for="(v, n) in AXES" :key="n" :aria-pressed="isAxis(v)" @click="setAxis(v)">{{ n }}</button>
        </div>
        <p v-if="current && !Object.values(AXES).some(isAxis)" class="note full">Custom direction {{ current.map((x) => fmtNum(x, 3)).join(", ") }}</p>
      </template>
    </div>
  </Section>
  <Section v-if="c" title="Pinned models" :aside="`Revision ${c.revision}`">
    <div class="props">
      <div v-for="v in c.variants" :key="v" class="full mono">{{ v }}</div>
      <p v-for="issue in craft.compiled?.issues.filter(i => i.line_id === lineId)" :key="issue.path" class="note full">{{ issue.path }} · {{ issue.message }}</p>
      <template v-if="c.kind === 'flat_mirror' && c.origin === 'team' && c.values.unit_mass_kg == null">
        <label class="k" for="allocate">Move from structure (kg)</label>
        <input id="allocate" v-model.number="mass" type="number" min="0" step="any" />
        <button class="btn full" @click="allocate">Allocate mirror mass</button>
        <p v-if="error" role="alert" class="full">{{ error }}</p>
      </template>
    </div>
  </Section>
</template>
