<script setup lang="ts">
import { computed, ref } from "vue"
import Section from "../Section.vue"
import { store, loadComparison, editMission, openStudy } from "../../store"
import { planValue } from "../../domain"
import { fmtElapsed, fmtNum, fmtUTC, humanize, shortId } from "../../format"

const run = computed(() => store.run!)
const others = computed(() => store.runs.filter((r) => r.status === "completed" && r.id !== run.value.id && r.study_id === run.value.study_id))
const compareId = ref<string>(store.compare?.id ?? "")
const change = () => loadComparison(compareId.value || null)
const rows = computed(() =>
  [run.value, store.compare].filter((r) => !!r).map((r) => ({
    id: shortId(r!.id),
    assets: r!.assets.length,
    scheduled: r!.stages[0]?.activities.length ?? 0,
    value: planValue(r!.stages[0]),
    elapsed: fmtElapsed(r!.elapsed_ms),
  })),
)
const canEdit = computed(() => {
  const s = openStudy()
  return s?.id === run.value.study_id && (!!s.document || s.editable)
})
// Stations whose uplink this run assumed (older runs didn't record the basis, so fall back to the flag).
const assumed = computed(() => (run.value.stations ?? []).filter((s) => (s.uplink_basis ? s.uplink_basis === "assumed_can_uplink" : s.uplink == null)))
const ex = computed(() => run.value.operations?.execution ?? {})
</script>

<template>
  <div class="insp-head">
    <div class="kind">Run</div>
    <h2 class="mono" style="font-size: 14px">{{ run.id }}</h2>
    <p>{{ run.name }} · started {{ new Date(run.inserted_at).toLocaleString() }}</p>
    <div class="actions">
      <span :class="['pill', run.status === 'completed' ? 'ok' : run.status === 'failed' ? 'warn' : 'neutral']">{{ humanize(run.status) }}</span>
      <span v-if="run.operations?.verification" :class="['pill', run.operations.verification === 'passed' ? 'ok' : 'warn']">Verification {{ run.operations.verification }}</span>
    </div>
    <p class="note">Read-only: every value here is what this run used. Edit the mission to try something else; the new run will be compared with this one.</p>
    <div class="actions">
      <button v-if="canEdit" class="btn primary" @click="editMission()">Edit mission</button>
      <a class="btn" :href="`/runs/${run.id}/artifacts/inputs`">Download inputs</a>
      <a v-if="run.status === 'completed'" class="btn" :href="`/runs/${run.id}/artifacts/report`">Download report</a>
    </div>
  </div>
  <Section title="Result">
    <div class="props">
      <div class="k">Elapsed</div><div class="v">{{ fmtElapsed(run.elapsed_ms) }}</div>
      <div class="k">Stages</div><div class="v">{{ run.stages.length }}</div>
      <div class="k">Initial plan</div><div class="v">{{ run.stages[0]?.activities.length ?? 0 }} of {{ run.requests.length }} scheduled</div>
      <template v-if="run.operations">
        <div class="k">Completed services</div><div class="v">{{ ex.simulated_completion_count ?? 0 }}</div>
        <div class="k">Expired</div><div class="v">{{ ex.accepted_expired_count ?? 0 }}</div>
        <div class="k">Simulated value</div><div class="v">{{ fmtNum(ex.simulated_completed_value) }}</div>
      </template>
      <template v-else>
        <div class="k">Plan value</div><div class="v">{{ fmtNum(planValue(run.stages[0])) }}</div>
      </template>
    </div>
  </Section>
  <Section title="Captured inputs">
    <div class="props">
      <div class="k">Library</div><div class="v">orbital_dynamics {{ run.library_version ?? "—" }}</div>
      <div class="k">Captured</div><div class="v">{{ run.captured_at ? new Date(run.captured_at).toLocaleString() : "—" }}</div>
      <div class="k">Epoch</div><div class="v">{{ fmtUTC(run.epoch_s) }}</div>
      <div class="k">Horizon</div><div class="v">{{ run.duration_s }} s</div>
      <template v-if="run.spacecraft_design"><div class="k">Design</div><div class="v text">{{ run.spacecraft_design.name }}</div></template>
      <template v-if="run.stations?.length">
        <div class="k">Ground stations</div>
        <div class="v text">{{ run.stations.length }}{{ assumed.length ? ` · ${assumed.length} uplink assumed` : "" }}</div>
        <p v-if="assumed.length" class="note">
          Planning assumed {{ assumed.map((s) => s.name).join(", ") }} could uplink: their uplink isn't documented. Uplink results that rely on them rest on that.
        </p>
      </template>
    </div>
  </Section>
  <Section title="Compare" :aside="others.length ? `${others.length} other runs` : ''">
    <div class="props">
      <template v-if="others.length">
        <label class="k" for="f-compare">Compare with</label>
        <select id="f-compare" v-model="compareId" class="select" @change="change">
          <option value="">Choose a run…</option>
          <option v-for="o in others" :key="o.id" :value="o.id">{{ shortId(o.id) }} · {{ new Date(o.inserted_at).toLocaleString() }}</option>
        </select>
        <table v-if="store.compare" class="cmp full">
          <thead><tr><th>Run</th><th>Craft</th><th>Scheduled</th><th>Value</th><th>Elapsed</th></tr></thead>
          <tbody><tr v-for="r in rows" :key="r.id"><td class="mono">{{ r.id }}</td><td>{{ r.assets }}</td><td>{{ r.scheduled }}</td><td>{{ fmtNum(r.value) }}</td><td>{{ r.elapsed }}</td></tr></tbody>
        </table>
        <p v-if="store.compare" class="note">Initial plans of each run. Runs may use different study inputs.</p>
      </template>
      <p v-else class="note">Run this study again to compare results.</p>
    </div>
  </Section>
</template>
