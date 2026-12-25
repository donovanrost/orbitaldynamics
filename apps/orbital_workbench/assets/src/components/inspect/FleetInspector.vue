<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import MissionItemActions from "./MissionItemActions.vue"
import { store, openStudy, setDraft, select } from "../../store"
import { fieldKey, findItem, groupAssets } from "../../mission"
import { assetToken } from "../../domain"
import { fmtNum } from "../../format"
import { detailedPlanning } from "../../design"
import type { FleetGroup } from "../../types"

const props = defineProps<{ id: string }>()
const study = computed(() => openStudy()!)
const key = computed(() => `study:${study.value.id}`)
const g = computed(() => findItem(study.value.document, "fleet", props.id) as FleetGroup)
const f = (name: string) => fieldKey("fleet", props.id, name)
const draft = (name: string) => store.drafts[key.value]?.[f(name)]

const designId = computed(() => draft("design_id") ?? g.value.design_id)
const design = computed(() => store.spacecraft.find((c) => c.id === designId.value))
const pickDesign = (e: Event) => setDraft(key.value, f("design_id"), (e.target as HTMLSelectElement).value, g.value.design_id)
const count = computed(() => Number(draft("count") ?? g.value.count) || 1)
const spacing = computed(() => g.value.spacing_deg ?? Math.min(2, 360 / count.value))
const run = computed(() => (store.run?.study_id === study.value.id ? store.run : null))
const inRun = computed(() => (run.value ? groupAssets(g.value).filter((a) => run.value!.assets.some((x) => x.id === a)) : []))
const conditionFields = [
  ["base_load_w","Base load","W",0], ["maneuver_w","Maneuver load","W",""], ["payload_w","Payload load","W",""],
  ["max_depth_of_discharge","Depth of discharge (blank for pack rating)","0–1",""],
  ["initial_wh","Initial battery energy","Wh",""], ["initial_temperature_k","Initial temperature","K",295],
  ["sink_temperature_k","Sink temperature","K",290], ["atmospheric_transmission","Atmospheric transmission","",0.8],
  ["solar_irradiance_w_m2","Solar irradiance","W/m²",1361], ["solar_angular_diameter_deg","Solar angular diameter","°",0.53]
] as const
const conditionValue = (name: string, fallback: string | number) => {
  const value = g.value.operating_conditions?.[name]
  return typeof value === "number" ? value : fallback
}
</script>

<template>
  <div class="insp-head">
    <div class="kind">Fleet group</div>
    <h2>{{ id }}</h2>
    <p>
      {{ count === 1 ? "One spacecraft" : `${count} spacecraft` }} of {{ design?.name ?? "a missing design" }} in a circular sun-synchronous orbit{{
        count > 1 ? `, ${fmtNum(spacing, 2)}° apart` : ""
      }}.
    </p>
    <MissionItemActions :study-id="study.id" kind="fleet" :id="id" />
  </div>

  <Section title="Group">
    <div class="props">
      <Field :draft-key="key" :field="f('id')" label="Name" :value="g.id" type="text" />
      <label class="k" for="fleet-design">Design</label>
      <select id="fleet-design" :class="['select', { changed: draft('design_id') != null }]" :value="designId" @change="pickDesign">
        <option v-if="!design" :value="designId">Missing design</option>
        <option v-for="c in store.spacecraft" :key="c.id" :value="c.id">{{ c.name }}</option>
      </select>
      <Field :draft-key="key" :field="f('count')" label="Spacecraft" :value="g.count" />
      <template v-if="count > 1">
        <Field :draft-key="key" :field="f('spacing_deg')" label="Phase spacing" :value="g.spacing_deg ?? ''" unit="°" />
        <p class="note">Blank spaces them 2° apart, or evenly around the orbit when that doesn't fit. Spacecraft are named {{ id }}-1 to {{ id }}-{{ count }}.</p>
      </template>
    </div>
  </Section>

  <Section title="Orbit" aside="circular SSO">
    <div class="props">
      <Field :draft-key="key" :field="f('altitude_km')" label="Altitude" :value="g.altitude_km" unit="km" />
      <Field :draft-key="key" :field="f('ltan_h')" label="Node local time" :value="g.ltan_h" unit="h" />
      <Field :draft-key="key" :field="f('phase_deg')" label="Phase at epoch" :value="g.phase_deg" unit="°" />
      <p class="note">Inclination follows from the altitude for a sun-synchronous orbit. Phase is the argument of latitude at the epoch, for the group's first spacecraft.</p>
    </div>
  </Section>

  <Section title="Operating conditions">
    <div class="props">
      <Field v-for="[name,label,unit,fallback] in conditionFields" :key="name" :draft-key="key"
        :field="fieldKey('fleet', id, 'operating_conditions', name)" :label="label" :unit="unit" :value="conditionValue(name,fallback)" />
      <Field :draft-key="key" :field="fieldKey('fleet', id, 'operating_conditions', 'initial_momentum_nms')"
        label="Initial momentum per wheel (blank for zero)" type="text" unit="N·m·s" :value="String(g.operating_conditions?.initial_momentum_nms ?? '')" />
      <p class="note">Blank mode loads use standby power. Blank initial energy starts with a full battery.</p>
    </div>
  </Section>

  <Section v-if="design" title="Design" :aside="design.assembly ? 'from parts' : 'fields'">
    <div class="props">
      <div class="k">Dry mass</div><div class="v">{{ fmtNum(design.compiled?.budgets.mass_kg ?? design.params.dry_mass_kg) }} kg</div>
      <template v-if="design.agility">
        <div class="k">Slew rate</div><div class="v">{{ fmtNum(design.agility.max_rate_deg_s, 2) }} °/s</div>
        <div class="k">Slew acceleration</div><div class="v">{{ fmtNum(design.agility.max_accel_deg_s2, 3) }} °/s²</div>
      </template>
      <p v-else class="note">Geometric planning only. {{ detailedPlanning(design).label }}.</p>
      <div class="actions full"><button class="btn" @click="select({ kind: 'design', id: design.id })">Open design</button></div>
    </div>
  </Section>

  <Section v-if="inRun.length" title="In the open run" :aside="inRun.length">
    <div class="props">
      <div class="list">
        <div v-for="a in inRun" :key="a" class="li" @click="select({ kind: 'asset', id: a })">
          <span class="swatch" :style="{ background: `var(${assetToken(run!, a)})` }"></span>{{ a }}
          <span class="mono">{{ fmtNum(run!.assets.find((x) => x.id === a)?.initial_argument_of_latitude_deg) }}°</span>
        </div>
      </div>
    </div>
  </Section>
</template>
