<script setup lang="ts">
import { computed, ref } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import { store, staleOpenRun, hasDraft, revertDraft, saveStudy, runOpenStudy, openStudyById, setStage, setDraft, select, convertToMission } from "../../store"
import { fmtRunTime, fmtUTC, fmtT } from "../../format"
import { assetToken, stageMeta } from "../../domain"

const props = defineProps<{ id: string }>()
const stale = computed(() => staleOpenRun(props.id))
const study = computed(() => store.studies.find((s) => s.id === props.id)!)
const key = computed(() => `study:${props.id}`)
const p = computed(() => study.value.params)
const run = computed(() => (store.run?.study_id === props.id ? store.run : null))
const isOpen = computed(() => store.openStudyId === props.id)
const designId = computed(() => store.drafts[key.value]?.spacecraft_id ?? p.value?.spacecraft_id ?? store.spacecraft[0]?.id ?? "")
const limits = computed(() => run.value?.stages[0]?.limits ?? [])
// Converting keeps the study's orbits, targets and requests and gives every spacecraft one design.
const converting = ref(false)
const convertDesign = ref(p.value?.spacecraft_id ?? study.value.summary.spacecraft_design?.id ?? store.spacecraft[0]?.id ?? "")
const pickDesign = (e: Event) => setDraft(key.value, "spacecraft_id", (e.target as HTMLSelectElement).value, p.value?.spacecraft_id ?? "")
</script>

<template>
  <div class="insp-head">
    <div class="kind">{{ study.kind === "operations" ? "Operations scenario" : "Illumination study" }}{{ stale ? " · current settings" : "" }}</div>
    <h2>{{ study.name }}</h2>
    <p v-if="study.kind === 'operations'">
      {{ study.summary.asset_count }} mirror spacecraft serve {{ study.summary.request_count }} night-side illumination requests through {{ study.summary.step_count }} scripted operations steps.
    </p>
    <p v-else-if="!study.editable">{{ study.summary.asset_count }} mirror spacecraft search for opportunities across {{ study.summary.request_count }} synthetic illumination requests.</p>
    <p v-else>Searches the horizon for illumination opportunities at one site and schedules the service.</p>
    <p v-if="stale" class="current-note">
      These are the current study settings. The run open on the map started {{ fmtRunTime(stale.inserted_at) }} and used the inputs captured then; edits apply to
      the next run. <button class="row-link link" @click="store.view = 'runs'">Run history</button>
    </p>
    <div class="actions">
      <template v-if="isOpen">
        <button class="btn primary" :disabled="store.starting || store.saving" @click="runOpenStudy">{{ hasDraft(key) ? "Save & run" : "Run study" }}</button>
        <button v-if="hasDraft(key)" class="btn" :disabled="store.saving" @click="saveStudy(id)">Save</button>
        <button v-if="hasDraft(key)" class="btn" @click="revertDraft(key)">Revert</button>
      </template>
      <button v-else class="btn primary" @click="openStudyById(id)">Open study</button>
      <button v-if="study.kind === 'illumination' && !hasDraft(key) && !converting" class="btn" @click="converting = true">Convert to mission…</button>
    </div>
  </div>
  <Section v-if="converting" title="Convert to mission">
    <div class="props">
      <p class="note">
        Makes this study an editable mission with the same orbits, targets and requests, planned geometrically. Every spacecraft uses the design you choose.
        Past runs are kept.
      </p>
      <label class="k" for="conv-design">Design</label>
      <select id="conv-design" v-model="convertDesign" class="select">
        <option v-for="c in store.spacecraft" :key="c.id" :value="c.id">{{ c.name }}</option>
      </select>
      <div class="actions full">
        <button class="btn primary" :disabled="!convertDesign" @click="convertToMission(id, convertDesign).then(() => (converting = false))">Convert</button>
        <button class="btn" @click="converting = false">Cancel</button>
      </div>
    </div>
  </Section>

  <template v-if="study.editable && p">
    <Section title="Study">
      <div class="props">
        <Field :draft-key="key" field="name" label="Name" :value="study.name" type="text" />
        <label class="k" for="f-design">Spacecraft design</label>
        <select id="f-design" class="select" :value="designId" @change="pickDesign">
          <option v-for="c in store.spacecraft" :key="c.id" :value="c.id">{{ c.name }}</option>
        </select>
        <Field :draft-key="key" field="fleet_size" label="Spacecraft" :value="p.fleet_size" />
        <Field :draft-key="key" field="duration_s" label="Horizon" :value="p.duration_s" unit="s" />
        <Field :draft-key="key" field="sample_step_s" label="Sample interval" :value="p.sample_step_s" unit="s" />
        <p class="note">Spacecraft share the design and are spaced 2° apart in argument of latitude, or evenly around the orbit for fleets above 180. Each study keeps its own copy of the design.</p>
      </div>
    </Section>
    <Section title="Target & service">
      <div class="props">
        <Field :draft-key="key" field="latitude_deg" label="Target latitude" :value="p.latitude_deg" unit="°" />
        <Field :draft-key="key" field="longitude_deg" label="Target longitude" :value="p.longitude_deg" unit="°" />
        <Field :draft-key="key" field="service_duration_s" label="Service duration" :value="p.service_duration_s" unit="s" />
        <Field :draft-key="key" field="target_radius_km" label="Target radius" :value="p.target_radius_km" unit="km" />
        <Field :draft-key="key" field="minimum_irradiance" label="Min nominal irradiance" :value="p.minimum_irradiance" unit="W/m²" />
      </div>
    </Section>
  </template>
  <Section v-else title="Definition">
    <div class="props">
      <div class="k">Mission id</div><div class="v">{{ study.summary.mission_id }}</div>
      <div class="k">Epoch</div><div class="v">{{ study.summary.epoch_s != null ? fmtUTC(study.summary.epoch_s) : "—" }}</div>
      <div class="k">Horizon</div><div class="v">{{ study.summary.duration_s }} s</div>
      <div class="k">Spacecraft</div><div class="v">{{ study.summary.asset_count }}</div>
      <div class="k">Requests</div><div class="v">{{ study.summary.request_count }}</div>
      <p class="note">This study uses a bundled definition and is read-only here.</p>
    </div>
  </Section>

  <Section v-if="run?.assets.length" title="Fleet in open run" :aside="`${run.assets.length} spacecraft`">
    <div class="props">
      <div class="list">
        <div v-for="a in run.assets" :key="a.id" class="li" @click="select({ kind: 'asset', id: a.id })">
          <span class="swatch" :style="{ background: `var(${assetToken(run, a.id)})` }"></span>{{ a.id }}
          <span class="mono">{{ a.altitude_km }} km · LTAN {{ a.local_time_ascending_node_h }} h</span>
        </div>
      </div>
    </div>
  </Section>
  <Section v-if="run && run.stages.length > 1" title="Scenario" :aside="`${run.steps.length} steps`">
    <div class="props">
      <div class="list">
        <div v-for="(s, i) in run.stages" :key="i" class="li" @click="setStage(i)">
          <span class="stage-n" :style="i === store.stage ? 'color: var(--focus)' : ''">{{ i + 1 }}</span>{{ s.name }}
          <span class="mono">{{ i === 0 ? "baseline" : stageMeta(run, i).kind }}{{ stageMeta(run, i).asOf != null ? ` · ${fmtT(stageMeta(run, i).asOf! - run.epoch_s)}` : "" }}</span>
        </div>
      </div>
    </div>
  </Section>
  <Section v-if="run" title="Numerics">
    <div class="props">
      <div class="k">Propagator</div><div class="v text">J2 · fixed-step RK4</div>
      <div class="k">Max integration step</div><div class="v">{{ run.mission.max_step_s ?? "—" }} s</div>
      <div class="k">Max sample gap</div><div class="v">{{ run.mission.max_sample_gap_s ?? "—" }} s</div>
      <div class="k">Environment</div><div class="v text">Frozen JPL / IERS</div>
    </div>
  </Section>
  <Section v-if="limits.length" title="Model limits" :aside="limits.length" :open="false">
    <ul class="limits"><li v-for="l in limits" :key="l">{{ l.charAt(0).toUpperCase() + l.slice(1) }}</li></ul>
  </Section>
</template>
