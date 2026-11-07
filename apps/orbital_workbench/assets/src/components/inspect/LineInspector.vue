<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import { store, kindOf, componentById, editAssembly, select } from "../../store"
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
  <Section v-if="c && kind" title="Datasheet">
    <div class="props">
      <template v-for="f in kind.fields.filter((x) => x.used)" :key="f.id">
        <div class="k">{{ f.label }}</div>
        <div class="v">{{ c.datasheet[f.id]?.value == null ? "—" : `${fmtNum(c.datasheet[f.id].value, 3)} ${f.unit === "fraction" ? "" : f.unit}` }}</div>
      </template>
    </div>
  </Section>
  <Section v-if="kind" title="Model" :open="false">
    <div class="props">
      <p class="note full">{{ kind.model.summary }}</p>
      <p class="note full"><b>Not modelled:</b> {{ kind.model.ignores }}</p>
    </div>
  </Section>
</template>
