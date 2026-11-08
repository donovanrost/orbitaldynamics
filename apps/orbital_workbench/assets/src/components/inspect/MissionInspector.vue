<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import { store, staleOpenRun, hasDraft, revertDraft, saveStudy, runOpenStudy, openStudyById, setDraft, select } from "../../store"
import { COMMANDING_DEFAULTS, COMMANDING_KEY, assetCount, fieldKey } from "../../mission"
import { fmtNum, fmtRunTime, fmtT, fmtUTC } from "../../format"
import type { Fidelity } from "../../types"

const props = defineProps<{ id: string }>()
const stale = computed(() => staleOpenRun(props.id))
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

const commandingOn = computed(() => {
  const d = drafts.value[COMMANDING_KEY]
  return d ? d === "on" : !!doc.value.commanding
})
const cmd = computed(() => doc.value.commanding ?? COMMANDING_DEFAULTS)
const setCommanding = (on: boolean) => setDraft(key.value, COMMANDING_KEY, on ? "on" : "off", doc.value.commanding ? "on" : "off")
const stationCount = computed(() => doc.value.stations?.length ?? 0)
const receiveOnly = computed(() => (doc.value.stations ?? []).filter((s) => s.uplink === false).length)
const exempt = computed(() => doc.value.requests.filter((r) => r.needs_uplink === false).length)
/** Designs whose spacecraft stop serving during a pass. */
const blockingDesigns = computed(() => designs.value.filter((d) => d.craft?.assembly?.bus.serve_during_uplink === false).map((d) => d.craft!.name.split(" ·")[0]))
</script>

<template>
  <div class="insp-head">
    <div class="kind">{{ stale ? "Mission · current settings" : "Mission" }}</div>
    <h2>{{ study.name }}</h2>
    <p>
      {{ spacecraft }} spacecraft in {{ doc.fleet.length }} {{ doc.fleet.length === 1 ? "group" : "groups" }} ·
      {{ doc.requests.length }} {{ doc.requests.length === 1 ? "request" : "requests" }} at {{ doc.targets.length }}
      {{ doc.targets.length === 1 ? "target" : "targets" }}{{ doc.stations?.length ? ` · ${doc.stations.length} ground ${doc.stations.length === 1 ? "station" : "stations"}` : "" }} · {{ fidelity }} planning. Edit the parts in the explorer.
    </p>
    <p v-if="stale" class="current-note">
      These are the current mission settings. The run open on the map started {{ fmtRunTime(stale.inserted_at) }} and used the inputs captured then; edits apply to
      the next run. <button class="row-link link" @click="store.view = 'runs'">Run history</button>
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

  <Section title="Commanding" :aside="commandingOn ? 'uplink required' : 'off'">
    <div class="props">
      <label class="check full"><input type="checkbox" :checked="commandingOn" @change="setCommanding(($event.target as HTMLInputElement).checked)" /> Services wait for a command uplink</label>
      <template v-if="commandingOn">
        <label class="k" for="cmd-route">Delivery</label>
        <select id="cmd-route" class="select" disabled title="Relaying over crosslinks isn't modelled yet">
          <option>Direct from a ground station</option>
        </select>
        <Field :draft-key="key" :field="fieldKey('doc', 'commanding', 'lead_time_s')" label="Lead time" :value="cmd.lead_time_s" unit="s" />
        <Field :draft-key="key" :field="fieldKey('doc', 'commanding', 'minimum_contact_s')" label="Minimum pass" :value="cmd.minimum_contact_s" unit="s" />
        <p class="note">
          A service waits for a pass to its own spacecraft that starts after the request is booked, lasts at least the minimum pass, and ends at least the lead
          time before the service starts. Relaying commands between spacecraft over crosslinks isn't modelled yet.
        </p>
        <template v-if="!stationCount">
          <p class="note warnnote">Add a ground station to plan uplinks. Until then, runs don't check them.</p>
          <div class="actions full">
            <button class="btn" :disabled="!isOpen" @click="select({ kind: 'pick-stations' })">Choose ground stations…</button>
          </div>
          <p class="note">
            {{ isOpen ? "Pick from known commercial sites (KSAT, SSC, AWS and others)." : "Open the mission to add one." }} You can also right-click the map for a custom
            site.
          </p>
        </template>
        <p v-if="stationCount && receiveOnly === stationCount" class="note warnnote">Every ground station in this mission is receive-only, so no pass can carry a command.</p>
        <p v-if="exempt" class="note">{{ exempt }} {{ exempt === 1 ? "request doesn't" : "requests don't" }} need an uplink.</p>
        <p class="note">
          <template v-if="blockingDesigns.length">{{ blockingDesigns.join(", ") }} can't serve during a pass, so every pass to {{ blockingDesigns.length === 1 ? "it" : "them" }} blocks service, even one that carries nothing. </template>
          <template v-else>Spacecraft keep serving during passes. A design can say otherwise in its Operations section.</template>
        </p>
      </template>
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
