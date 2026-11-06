<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import { store, hasDraft, revertDraft, saveDesign, createStudyFromDesign, createDesign } from "../../store"

const props = defineProps<{ id: string }>()
const craft = computed(() => store.spacecraft.find((c) => c.id === props.id)!)
const key = computed(() => `design:${props.id}`)
const p = computed(() => craft.value.params)
const usedBy = computed(() => store.studies.filter((s) => s.params?.spacecraft_id === props.id))
</script>

<template>
  <div class="insp-head">
    <div class="kind">Spacecraft design</div>
    <h2>{{ craft.name }}</h2>
    <p>A reusable design. Studies keep the copy they captured, so saving here changes future studies only.</p>
    <div class="actions">
      <template v-if="hasDraft(key)">
        <button class="btn primary" :disabled="store.saving" @click="saveDesign(id)">Save design</button>
        <button class="btn" @click="revertDraft(key)">Revert</button>
      </template>
      <template v-else>
        <button class="btn primary" @click="createStudyFromDesign(craft)">New study from design</button>
        <button class="btn" @click="createDesign(craft)">Duplicate</button>
      </template>
    </div>
  </div>
  <Section title="Design">
    <div class="props">
      <Field :draft-key="key" field="name" label="Name" :value="craft.name" type="text" />
    </div>
  </Section>
  <Section title="Orbit & bus">
    <div class="props">
      <Field :draft-key="key" field="altitude_km" label="Orbit altitude" :value="p.altitude_km" unit="km" />
      <Field :draft-key="key" field="node_hour" label="Ascending node local time" :value="p.node_hour" unit="h" />
      <Field :draft-key="key" field="dry_mass_kg" label="Dry mass" :value="p.dry_mass_kg" unit="kg" />
      <Field :draft-key="key" field="energy_wh" label="Energy budget" :value="p.energy_wh" unit="Wh" />
      <p class="note">Circular sun-synchronous orbit. Energy is a fixed scheduling budget; the operations scenario adds dynamic battery, wheel and thermal models.</p>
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
  <Section title="Used by" :aside="usedBy.length">
    <div class="props">
      <div class="list">
        <div v-for="s in usedBy" :key="s.id" class="li">{{ s.name }}<span class="mono">study</span></div>
        <div v-if="!usedBy.length" class="k">No studies use this design yet</div>
      </div>
    </div>
  </Section>
</template>
