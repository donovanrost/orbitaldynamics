<script setup lang="ts">
import { computed } from "vue"
import { store, openStudy, runOpenStudy, openRun, studyRuns, latestRun } from "../store"
import { fmtRunTime } from "../format"
import RunHistory from "./RunHistory.vue"
import { MOD } from "../commands"
import GroundTrack from "./GroundTrack.vue"
import PlanChanges from "./PlanChanges.vue"

const run = computed(() => store.run)
const study = computed(openStudy)
const runs = computed(() => studyRuns(store.openStudyId))
const latest = computed(latestRun)
</script>

<template>
  <div class="viewport">
    <div class="vtabs" role="tablist">
      <button class="vtab" role="tab" :aria-selected="store.view === 'map'" @click="store.view = 'map'">Ground track</button>
      <button class="vtab" role="tab" :aria-selected="store.view === 'diff'" @click="store.view = 'diff'">Plan changes</button>
      <button v-if="study" class="vtab" role="tab" :aria-selected="store.view === 'runs'" @click="store.view = 'runs'">
        Runs<span v-if="runs.length" class="n">{{ runs.length }}</span>
      </button>
      <div v-if="run && run.study_id === store.openStudyId" class="open-run">
        <button class="open-run-label" title="Show every run of this study" @click="store.view = 'runs'">
          <span class="k">Showing</span> run from {{ fmtRunTime(run.inserted_at) }}<span v-if="latest && latest.id !== run.id" class="older"> · older run</span>
        </button>
        <button v-if="latest && latest.id !== run.id" class="btn sm" @click="openRun(latest.id, { push: true })">Open latest</button>
      </div>
    </div>
    <div class="vbody">
      <GroundTrack v-show="store.view === 'map'" />
      <PlanChanges v-if="store.view === 'diff'" />
      <RunHistory v-if="store.view === 'runs'" />

      <template v-if="store.view !== 'runs'">
        <div v-if="!store.ready || store.runLoading" class="overlay">
          <div class="overlay-card"><span class="spinner"></span><div><h3>Loading…</h3></div></div>
        </div>
        <div v-else-if="!run && study" :class="['overlay', { 'at-foot': !!study.document }]">
          <div class="overlay-card">
            <div>
              <h3>{{ study.name }} hasn't been run yet</h3>
              <p v-if="study.document">Drag targets to move them, or right-click the map to add one. Runs capture the inputs and library version, so every result can be reproduced.</p>
              <p v-else>Runs capture the study's inputs and the library version, so every result can be reproduced.</p>
              <div class="actions"><button class="btn primary" :disabled="store.starting" @click="runOpenStudy">{{ study.document ? "Run mission" : "Run study" }} <kbd class="mono">{{ MOD }}↵</kbd></button></div>
            </div>
          </div>
        </div>
        <div v-else-if="run && (run.status === 'queued' || run.status === 'running')" class="overlay">
          <div class="overlay-card">
            <span class="spinner"></span>
            <div>
              <h3>{{ run.phase }}</h3>
              <p>{{ run.status === "queued" ? "Waiting for the study queue." : "The engine is working. You can close this tab; the run continues on the server." }}</p>
            </div>
          </div>
        </div>
        <div v-else-if="run && run.status === 'failed'" class="overlay">
          <div class="overlay-card failed">
            <span class="err-mark">!</span>
            <div>
              <h3>{{ run.phase }}</h3>
              <p>{{ run.error ?? "The run stopped without an explanation. Check the server log." }}</p>
              <div class="actions">
                <a class="btn" :href="`/runs/${run.id}/artifacts/inputs`">Download inputs</a>
                <button class="btn primary" :disabled="store.starting" @click="runOpenStudy">Run again</button>
              </div>
            </div>
          </div>
        </div>
      </template>
    </div>
  </div>
</template>
