<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import { store, hasDraft, revertDraft, saveDesign, createMission, createDesign, editAssembly, buildFromParts, designUsers, setWorkspace, openStudyById } from "../../store"
import { fmtNum } from "../../format"
import { detailedPlanning } from "../../design"

const props = defineProps<{ id: string }>()
const craft = computed(() => store.spacecraft.find((c) => c.id === props.id)!)
const readiness = computed(() => detailedPlanning(craft.value))
const key = computed(() => `design:${props.id}`)
const p = computed(() => craft.value.params)
const usedBy = computed(() => designUsers(props.id))
const openUser = (id: string) => (setWorkspace("missions"), openStudyById(id))
const a = computed(() => craft.value.assembly)
const vec = (v?: number[]) => (v ?? []).map((x) => fmtNum(x, 3)).join(", ")
const compiled = computed(() => craft.value.compiled)
const b = computed(() => compiled.value?.budgets)

const setTarget = (field: string, raw: string) =>
  editAssembly(props.id, (asm) => {
    const n = raw.trim() === "" ? null : Number(raw)
    if (n === null || (Number.isFinite(n) && n > 0)) asm.targets = { ...(asm.targets ?? {}), [field]: n }
  })
const setBus = (field: string, raw: string) =>
  editAssembly(props.id, (asm) => {
    const n = Number(raw)
    if (Number.isFinite(n)) (asm.bus as unknown as Record<string, number>)[field] = n
  })
const setInertia = (raw: string) =>
  editAssembly(props.id, (asm) => {
    const nums = raw.split(/[\s,]+/).filter(Boolean).map(Number)
    if (nums.length === 3 && nums.every((x) => x > 0)) asm.bus.principal_moments_kg_m2 = nums
  })
const setThermal = (field: string, raw: string) =>
  editAssembly(props.id, (asm) => {
    const n = Number(raw)
    if (Number.isFinite(n)) asm.bus.thermal[field] = n
  })
const setMode = (field: "maneuver_w" | "payload_w", raw: string) =>
  editAssembly(props.id, (asm) => {
    const n = raw.trim() === "" ? null : Number(raw)
    if (n === null || (Number.isFinite(n) && n >= 0)) asm.bus.modes = { ...(asm.bus.modes ?? {}), [field]: n }
  })
const setServeDuringUplink = (on: boolean) =>
  editAssembly(props.id, (asm) => {
    asm.bus.serve_during_uplink = on
  })
const setAxis = (raw: string) =>
  editAssembly(props.id, (asm) => {
    const nums = raw.split(/[\s,]+/).filter(Boolean).map(Number)
    if (nums.length === 3 && nums.every(Number.isFinite) && nums.some((x) => x !== 0)) asm.bus.payload_axis = nums
  })
// Standby is the base load plus the wheels' steady draw; a blank mode load means the same.
const standby = computed(() => b.value?.steady_load_w ?? 0)
const THERMAL = [
  ["heat_capacity_j_k", "Heat capacity", "J/K"],
  ["conductance_w_k", "Conductance to sink", "W/K"],
  ["sink_temperature_k", "Sink temperature", "K"],
  ["initial_temperature_k", "Initial temperature", "K"],
  ["minimum_temperature_k", "Minimum temperature", "K"],
  ["maximum_temperature_k", "Maximum temperature", "K"],
] as const
</script>

<template>
  <div class="insp-head">
    <div class="kind">Spacecraft design</div>
    <h2>{{ craft.name }}</h2>
    <p v-if="a">Built from catalog parts. Mass, the mirror payload and the energy budget follow from the parts. Missions use the parts as they are when a run starts; past runs keep what they captured.</p>
    <p v-else>A reusable design defined by fields. Missions use it as it is when a run starts; past runs keep what they captured.</p>
    <div class="actions">
      <template v-if="hasDraft(key)">
        <button class="btn primary" :disabled="store.saving" @click="saveDesign(id)">Save design</button>
        <button class="btn" @click="revertDraft(key)">Revert</button>
      </template>
      <template v-else>
        <button class="btn primary" @click="createMission(craft)">New mission from design</button>
        <button class="btn" @click="createDesign(craft)">Duplicate</button>
        <button v-if="!a" class="btn" @click="buildFromParts(id)">Build from parts</button>
      </template>
    </div>
  </div>
  <Section title="Design">
    <div class="props">
      <Field :draft-key="key" field="name" label="Name" :value="craft.name" type="text" />
    </div>
  </Section>
  <Section title="Orbit">
    <div class="props">
      <Field :draft-key="key" field="altitude_km" label="Orbit altitude" :value="p.altitude_km" unit="km" />
      <Field :draft-key="key" field="node_hour" label="Ascending node local time" :value="p.node_hour" unit="h" />
      <p class="note">Circular sun-synchronous orbit, flown by illumination studies. Missions set each fleet group's orbit instead.</p>
    </div>
  </Section>

  <template v-if="a && compiled && b">
    <Section title="Targets">
      <div class="props">
        <label class="k" for="tgt-mass">Launch mass limit</label>
        <span class="inp"><input id="tgt-mass" type="number" step="any" min="0" placeholder="none" :value="a.targets?.mass_kg ?? ''" @change="setTarget('mass_kg', ($event.target as HTMLInputElement).value)" /><em>kg</em></span>
        <p class="note full">The design's own limits. The mass budget is drawn against this.</p>
      </div>
    </Section>

    <Section title="Bus">
      <div class="props">
        <label class="k" for="bus-mass">Structure mass</label>
        <span class="inp"><input id="bus-mass" type="number" step="any" :value="a.bus.structure_mass_kg" @change="setBus('structure_mass_kg', ($event.target as HTMLInputElement).value)" /><em>kg</em></span>
        <label class="k" for="bus-load">Base load</label>
        <span class="inp"><input id="bus-load" type="number" step="any" :value="a.bus.base_load_w" @change="setBus('base_load_w', ($event.target as HTMLInputElement).value)" /><em>W</em></span>
        <label class="k" for="bus-inertia">Principal moments</label>
        <span class="inp"><input id="bus-inertia" :value="vec(a.bus.principal_moments_kg_m2)" @change="setInertia(($event.target as HTMLInputElement).value)" /><em>kg·m²</em></span>
      </div>
    </Section>

    <Section title="Operations" :aside="readiness.ready ? 'detailed planning ready' : 'detailed planning blocked'">
      <div class="props">
        <p class="note full">How the design flies in detailed planning: slews between services, settles, then tracks. Every watt drawn is assumed to heat the thermal node.</p>
        <p v-if="!readiness.ready" class="note full">Detailed planning is blocked: {{ readiness.reason }}. These settings apply once it isn't.</p>
        <template v-if="craft.agility">
          <div class="k">Slew acceleration</div><div class="v">{{ fmtNum(craft.agility.max_accel_deg_s2, 3) }} °/s²</div>
          <div class="k">Slew rate</div><div class="v">{{ fmtNum(craft.agility.max_rate_deg_s, 3) }} °/s</div>
          <p class="note full">From the weakest wheel's torque and momentum against the principal moments, capped by the mirror's tracking rate.</p>
        </template>
        <label class="k" for="ops-settle">Settling time</label>
        <span class="inp"><input id="ops-settle" type="number" step="any" min="0" :value="a.bus.settling_s ?? 5" @change="setBus('settling_s', ($event.target as HTMLInputElement).value)" /><em>s</em></span>
        <div class="k">Standby load</div><div class="v">{{ fmtNum(standby, 3) }} W</div>
        <label class="k" for="ops-man">Maneuver load</label>
        <span class="inp"><input id="ops-man" type="number" step="any" min="0" :placeholder="`${fmtNum(standby, 3)} (standby)`" :value="a.bus.modes?.maneuver_w ?? ''" @change="setMode('maneuver_w', ($event.target as HTMLInputElement).value)" /><em>W</em></span>
        <label class="k" for="ops-pay">Payload load</label>
        <span class="inp"><input id="ops-pay" type="number" step="any" min="0" :placeholder="`${fmtNum(standby, 3)} (standby)`" :value="a.bus.modes?.payload_w ?? ''" @change="setMode('payload_w', ($event.target as HTMLInputElement).value)" /><em>W</em></span>
        <label class="k" for="ops-axis">Mirror normal</label>
        <span class="inp"><input id="ops-axis" :value="vec(a.bus.payload_axis ?? [0, 0, 1])" @change="setAxis(($event.target as HTMLInputElement).value)" /><em>body</em></span>
        <label class="check full">
          <input type="checkbox" :checked="a.bus.serve_during_uplink !== false" @change="setServeDuringUplink(($event.target as HTMLInputElement).checked)" /> Can serve during uplink passes
        </label>
        <p class="note full">Off when the antenna and the mirror can't point where they need to at once. Then every pass to the spacecraft blocks service, in any planning fidelity.</p>
      </div>
    </Section>

    <Section title="Thermal node" :open="false">
      <div class="props">
        <p class="note full">One isothermal node with linear rejection to a fixed sink. A property of the design, not a part.</p>
        <template v-for="[f, label, u] in THERMAL" :key="f">
          <label class="k" :for="`th-${f}`">{{ label }}</label>
          <span class="inp"><input :id="`th-${f}`" type="number" step="any" :value="a.bus.thermal[f]" @change="setThermal(f, ($event.target as HTMLInputElement).value)" /><em>{{ u }}</em></span>
        </template>
      </div>
    </Section>

  </template>

  <template v-else>
    <Section title="Bus">
      <div class="props">
        <Field :draft-key="key" field="dry_mass_kg" label="Dry mass" :value="p.dry_mass_kg" unit="kg" />
        <Field :draft-key="key" field="energy_wh" label="Energy budget" :value="p.energy_wh" unit="Wh" />
        <p class="note">Energy is a fixed scheduling budget here. Build the design from parts to model its battery, panels and wheels.</p>
      </div>
    </Section>
    <Section title="Mirror payload">
      <div class="props">
        <Field :draft-key="key" field="mirror_area_m2" label="Reflective area" :value="p.mirror_area_m2" unit="m²" />
        <Field :draft-key="key" field="mirror_dimension_m" label="Max mirror dimension" :value="p.mirror_dimension_m" unit="m" />
        <Field :draft-key="key" field="reflectivity" label="Reflectivity" :value="p.reflectivity" />
        <Field :draft-key="key" field="tracking_rate" label="Max tracking rate" :value="p.tracking_rate" unit="°/s" />
      </div>
    </Section>
  </template>

  <Section title="Used by" :aside="usedBy.length">
    <div class="props">
      <div class="list">
        <button v-for="s in usedBy" :key="s.id" class="li" :title="`Open ${s.name}`" @click="openUser(s.id)">{{ s.name }}<span class="mono">{{ s.document ? "mission" : "study" }}</span></button>
        <div v-if="!usedBy.length" class="k">No mission or study uses this design yet</div>
      </div>
    </div>
  </Section>
</template>

<style scoped>
.part {
  padding: 7px 0;
  border-top: 1px solid var(--line-soft);
}
.part:first-child {
  border-top: 0;
}
.part-top {
  display: flex;
  align-items: center;
  gap: 8px;
}
.part-top .mono {
  margin-left: auto;
  color: var(--fg3);
}
.part-name {
  color: var(--fg);
  text-align: left;
  font-size: 12px;
}
.part-name:hover {
  color: var(--focus);
}
.part-fields {
  display: flex;
  gap: 12px;
  margin-top: 5px;
  font-size: 11px;
  color: var(--fg3);
}
.part-fields label {
  display: flex;
  align-items: center;
  gap: 6px;
}
.mini {
  width: 46px;
  height: 22px;
  border: 1px solid var(--line);
  border-radius: 4px;
  background: var(--bg);
  color: var(--fg);
  font: 11px var(--font-mono);
  padding: 0 5px;
}
.mini.wide {
  width: 96px;
}
.x {
  color: var(--fg3);
  padding: 0 2px;
}
.sub {
  padding-left: 10px;
  font-size: 11px;
  color: var(--fg3);
}
</style>
