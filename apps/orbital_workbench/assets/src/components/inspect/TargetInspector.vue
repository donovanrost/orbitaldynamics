<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import MissionItemActions from "./MissionItemActions.vue"
import { store, openStudy, select, addMissionItem, hasDraft } from "../../store"
import { fieldKey, findItem } from "../../mission"
import { fmtLat, fmtLon, shortId } from "../../format"
import type { MissionTarget } from "../../types"

const props = defineProps<{ id: string }>()
const study = computed(() => openStudy()!)
const key = computed(() => `study:${study.value.id}`)
const t = computed(() => findItem(study.value.document, "target", props.id) as MissionTarget)
const f = (name: string) => fieldKey("target", props.id, name)
const requests = computed(() => study.value.document!.requests.filter((r) => r.target === props.id))
// The open run's results refer to where the target was when it ran, which may differ now.
const run = computed(() => (store.run?.study_id === study.value.id && store.run.status === "completed" ? store.run : null))
const ranAt = computed(() => run.value?.requests.find((r) => r.target === props.id))
const draftMoved = computed(() => Object.keys(store.drafts[key.value] ?? {}).some((k) => k === f("latitude_deg") || k === f("longitude_deg")))
const moved = computed(
  () => !!ranAt.value && (Math.abs(ranAt.value.lat - t.value.latitude_deg) > 1e-6 || Math.abs(ranAt.value.lon - t.value.longitude_deg) > 1e-6),
)
</script>

<style scoped>
.stale {
  margin: 0 16px 10px;
  padding: 7px 9px;
  border: 1px dashed var(--line);
  border-radius: 5px;
  color: var(--fg2);
  font-size: 11.5px;
  line-height: 1.5;
}
</style>

<template>
  <div class="insp-head">
    <div class="kind">Target</div>
    <h2>{{ t.name }}</h2>
    <p>A ground point at {{ fmtLat(t.latitude_deg) }} {{ fmtLon(t.longitude_deg) }}. Requests at this target are served only while it is above {{ t.minimum_elevation_deg }}° elevation.</p>
    <MissionItemActions :study-id="study.id" kind="target" :id="id">
      <button v-if="!hasDraft(key)" class="btn" :disabled="store.saving" @click="addMissionItem(study.id, 'request', { target: id })">New request here</button>
    </MissionItemActions>
  </div>

  <p v-if="run && ranAt && (moved || draftMoved)" class="stale">
    Run {{ shortId(run.id) }} served this target at {{ fmtLat(ranAt.lat) }} {{ fmtLon(ranAt.lon) }}, shown dashed on the map. Its results don't reflect the
    {{ moved ? "new position" : "move you haven't saved yet" }}; run the mission again to plan there.
  </p>
  <p v-else-if="run && !ranAt" class="stale">Added since run {{ shortId(run.id) }}. Run the mission to plan it.</p>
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
