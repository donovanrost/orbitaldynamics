<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import MissionItemActions from "./MissionItemActions.vue"
import { store, openStudy, select, addMissionItem, hasDraft } from "../../store"
import { fieldKey, findItem } from "../../mission"
import { fmtLat, fmtLon } from "../../format"
import type { MissionTarget } from "../../types"

const props = defineProps<{ id: string }>()
const study = computed(() => openStudy()!)
const key = computed(() => `study:${study.value.id}`)
const t = computed(() => findItem(study.value.document, "target", props.id) as MissionTarget)
const f = (name: string) => fieldKey("target", props.id, name)
const requests = computed(() => study.value.document!.requests.filter((r) => r.target === props.id))
</script>

<template>
  <div class="insp-head">
    <div class="kind">Target</div>
    <h2>{{ t.name }}</h2>
    <p>A ground point at {{ fmtLat(t.latitude_deg) }} {{ fmtLon(t.longitude_deg) }}. Requests at this target are served only while it is above {{ t.minimum_elevation_deg }}° elevation.</p>
    <MissionItemActions :study-id="study.id" kind="target" :id="id">
      <button v-if="!hasDraft(key)" class="btn" :disabled="store.saving" @click="addMissionItem(study.id, 'request', { target: id })">New request here</button>
    </MissionItemActions>
  </div>

  <Section title="Target">
    <div class="props">
      <Field :draft-key="key" :field="f('id')" label="Name" :value="t.id" type="text" />
      <Field :draft-key="key" :field="f('latitude_deg')" label="Latitude" :value="t.latitude_deg" unit="°" />
      <Field :draft-key="key" :field="f('longitude_deg')" label="Longitude" :value="t.longitude_deg" unit="°" />
      <Field :draft-key="key" :field="f('altitude_km')" label="Altitude" :value="t.altitude_km" unit="km" />
      <Field :draft-key="key" :field="f('minimum_elevation_deg')" label="Minimum elevation" :value="t.minimum_elevation_deg" unit="°" />
      <p class="note">North and east are positive. Renaming a target updates the requests that use it.</p>
    </div>
  </Section>

  <Section title="Requests here" :aside="requests.length">
    <div class="props">
      <div class="list">
        <div v-for="r in requests" :key="r.id" class="li" @click="select({ kind: 'request', id: r.id })">
          <span class="glyph">●</span>{{ r.id }}<span class="mono">{{ r.duration_s }} s</span>
        </div>
        <div v-if="!requests.length" class="k">No requests at this target yet</div>
      </div>
    </div>
  </Section>
</template>
