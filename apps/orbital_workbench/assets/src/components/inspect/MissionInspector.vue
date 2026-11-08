<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import { store, hasDraft, revertDraft, saveStudy, runOpenStudy, openStudyById, setDraft, select } from "../../store"
import { assetCount, fieldKey } from "../../mission"
import { fmtNum, fmtT, fmtUTC } from "../../format"
import type { Fidelity } from "../../types"

const props = defineProps<{ id: string }>()
const study = computed(() => store.studies.find((s) => s.id === props.id)!)
const doc = computed(() => study.value.document!)
const key = computed(() => `study:${props.id}`)
const drafts = computed(() => store.drafts[key.value] ?? {})
const run = computed(() => (store.run?.study_id === props.id ? store.run : null))
const isOpen = computed(() => store.openStudyId === props.id)
const limits = computed(() => run.value?.stages[0]?.limits ?? [])

const fidelity = computed(() => (drafts.value[fieldKey("doc", "fidelity")] ?? doc.value.fidelity) as Fidelity)
const setFidelity = (f: Fidelity) => setDraft(key.value, fieldKey("doc", "fidelity"), f, doc.value.fidelity)
const horizon = computed(() => Number(drafts.value[fieldKey("doc", "duration_s")] ?? doc.value.duration_s) || 0)

const designs = computed(() =>
  [...new Set(doc.value.fleet.map((g) => g.design_id))].map((id) => ({ id, craft: store.spacecraft.find((c) => c.id === id) })),
)
/** Designs detailed planning can't model: not built from parts, or without three working wheels. */
const notDetailed = computed(() => designs.value.filter((d) => !d.craft?.agility).map((d) => d.craft?.name.split(" ·")[0] ?? "a missing design"))
const spacecraft = computed(() => assetCount(doc.value))
// What we've measured so far (see the slice 1 notes): one spacecraft and request over 6,000 s plans
// in a few seconds; 12 × 36 over 6,000 s runs out of evaluations. Warn well before the latter.
const heavy = computed(() => spacecraft.value * doc.value.requests.length > 4 || horizon.value > 6000)
</script>

<template>
  <div class="insp-head">
    <div class="kind">Mission</div>
    <h2>{{ study.name }}</h2>
    <p>
      {{ spacecraft }} spacecraft in {{ doc.fleet.length }} {{ doc.fleet.length === 1 ? "group" : "groups" }} ·
      {{ doc.requests.length }} {{ doc.requests.length === 1 ? "request" : "requests" }} at {{ doc.targets.length }}
      {{ doc.targets.length === 1 ? "target" : "targets" }}{{ doc.stations?.length ? ` · ${doc.stations.length} ground ${doc.stations.length === 1 ? "station" : "stations"}` : "" }} · {{ fidelity }} planning. Edit the parts in the explorer.
    </p>
    <div class="actions">
      <template v-if="isOpen">
        <button class="btn primary" :disabled="store.starting || store.saving" @click="runOpenStudy">{{ hasDraft(key) ? "Save & run" : "Run mission" }}</button>
        <button v-if="hasDraft(key)" class="btn" :disabled="store.saving" @click="saveStudy(id)">Save</button>
        <button v-if="hasDraft(key)" class="btn" @click="revertDraft(key)">Revert all</button>
      </template>
      <button v-else class="btn primary" @click="openStudyById(id)">Open mission</button>
      <button v-if="isOpen && !hasDraft(key)" class="btn" @click="select({ kind: 'generate' })">Generate requests…</button>
    </div>
  </div>

  <Section title="Mission">
    <div class="props">
      <Field :draft-key="key" field="name" label="Name" :value="study.name" type="text" />
      <div class="k">Epoch</div><div class="v">{{ fmtUTC(doc.epoch_s) }}</div>
      <Field :draft-key="key" :field="fieldKey('doc', 'duration_s')" label="Horizon" :value="doc.duration_s" unit="s" />
      <Field :draft-key="key" :field="fieldKey('doc', 'sample_step_s')" label="Sample interval" :value="doc.sample_step_s" unit="s" />
      <template v-if="fidelity === 'geometric'">
        <Field :draft-key="key" :field="fieldKey('doc', 'asset_separation_s')" label="Time between services" :value="doc.asset_separation_s ?? 0" unit="s" />
        <p class="note">Geometric planning doesn't simulate slews, so each spacecraft waits this long between services instead.</p>
      </template>
      <p class="note">The epoch is fixed for now: the bundled Sun and Earth-orientation data start there. Horizon is {{ fmtT(horizon).slice(2) }}.</p>
    </div>
  </Section>

  <Section title="Planning fidelity" :aside="fidelity">
    <div class="props">
      <div class="choice" role="radiogroup" aria-label="Planning fidelity">
        <label :class="{ on: fidelity === 'geometric' }">
          <input type="radio" name="fidelity" value="geometric" :checked="fidelity === 'geometric'" @change="setFidelity('geometric')" />
          <b>Geometric</b>
          <small>Orbit, lighting and visibility, with each request's fixed energy cost against the design's energy budget. Seconds for large missions.</small>
        </label>
        <label :class="{ on: fidelity === 'detailed', off: notDetailed.length && fidelity !== 'detailed' }">
          <input
            type="radio"
            name="fidelity"
            value="detailed"
            :checked="fidelity === 'detailed'"
            :disabled="!!notDetailed.length && fidelity !== 'detailed'"
            @change="setFidelity('detailed')"
          />
          <b>Detailed</b>
          <small>Also plans each slew from the reaction wheels and inertia, and checks battery charge, wheel momentum and temperature from the parts.</small>
        </label>
      </div>
      <p v-if="notDetailed.length" class="note">
        Detailed planning needs every design built from parts with three reaction wheels. {{ notDetailed.join(", ") }}
        {{ notDetailed.length === 1 ? "isn't" : "aren't" }}.
      </p>
      <p v-if="fidelity === 'detailed' && heavy" class="note warnnote">
        This mission plans {{ spacecraft }} spacecraft × {{ doc.requests.length }} requests over {{ fmtNum(horizon) }} s. Detailed planning takes a few seconds for 1 × 1 over
        6,000 s, but 12 × 36 over 6,000 s ran out of evaluations after about 4 minutes. If it stops, shorten the horizon or use geometric planning.
      </p>
    </div>
  </Section>

  <Section title="Designs" :aside="designs.length">
    <div class="props">
      <div class="list">
        <div v-for="d in designs" :key="d.id" class="li" @click="d.craft && select({ kind: 'design', id: d.id })">
          <span class="glyph">◇</span>{{ d.craft?.name ?? "Missing design" }}
          <span class="mono">{{ d.craft?.agility ? `${fmtNum(d.craft.agility.max_rate_deg_s, 2)} °/s` : d.craft?.assembly ? "needs 3 wheels" : "fields only" }}</span>
        </div>
      </div>
      <p class="note">Runs use each design's parts as they are when the run starts.</p>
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

<style scoped>
.warnnote {
  color: var(--warn, var(--sun));
}
</style>
