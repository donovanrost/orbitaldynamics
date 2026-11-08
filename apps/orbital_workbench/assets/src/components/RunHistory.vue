<script setup lang="ts">
import { computed, ref, watch } from "vue"
import { api } from "../api"
import { store, openStudy, openRun, loadComparison, studyRuns } from "../store"
import { fmtElapsed, fmtRunTime, fmtT, humanize, shortId } from "../format"
import type { RunHistoryEntry } from "../types"

// Every run of the open study, with what it found and what it was given.
const study = computed(openStudy)
const rows = ref<RunHistoryEntry[]>([])
const loading = ref(false)
const error = ref<string | null>(null)

// Refetch when the study changes or one of its runs changes status.
const signature = computed(() => `${store.openStudyId}|${studyRuns(store.openStudyId).map((r) => r.status).join()}`)
watch(
  signature,
  async () => {
    const id = store.openStudyId
    if (!id) return (rows.value = [])
    loading.value = true
    try {
      const list = await api.runHistory(id)
      if (store.openStudyId === id) (rows.value = list), (error.value = null)
    } catch (e) {
      error.value = e instanceof Error ? e.message : String(e)
    } finally {
      loading.value = false
    }
  },
  { immediate: true },
)

const outcome = (r: RunHistoryEntry) => {
  if (r.status === "failed") return "Failed"
  if (r.status !== "completed") return humanize(r.status)
  const n = r.inputs.request_count
  const main = r.completed_services != null ? `${r.completed_services} of ${n} completed` : `${r.initial_scheduled ?? 0} of ${n} scheduled`
  return r.stage_count > 1 ? `${main} · ${r.stage_count} stages` : main
}
const inputs = (r: RunHistoryEntry) =>
  [
    `${r.inputs.asset_count} spacecraft`,
    `${r.inputs.request_count} ${r.inputs.request_count === 1 ? "request" : "requests"}`,
    r.inputs.duration_s != null ? fmtT(r.inputs.duration_s).slice(2) : null,
    r.inputs.step_count ? `${r.inputs.step_count} steps` : null,
  ]
    .filter(Boolean)
    .join(" · ")
const changed = (r: RunHistoryEntry) =>
  r.changed == null ? "First run" : r.changed.length ? `Changed: ${r.changed.map((k) => humanize(k).toLowerCase()).join(", ")}` : "Same inputs"

const isOpen = (r: RunHistoryEntry) => store.run?.id === r.id
const canCompare = (r: RunHistoryEntry) => r.status === "completed" && !isOpen(r) && store.run?.status === "completed"
function open(r: RunHistoryEntry) {
  store.view = "map"
  openRun(r.id, { push: true })
}
async function compare(r: RunHistoryEntry) {
  await loadComparison(r.id)
  store.view = "diff"
}
</script>

<template>
  <section class="history">
    <div class="history-head">
      <h2>Runs of {{ study?.name ?? "this study" }}</h2>
      <p class="sub">
        Each run keeps the inputs it started with. Edits to the mission only apply to the next run. Open a run to view its results, or compare it with the
        open run in Plan changes.
      </p>
    </div>
    <p v-if="error" class="sub">The run history couldn't load: {{ error }}</p>
    <p v-else-if="!rows.length && !loading" class="sub">No runs yet. Press Run to start one.</p>
    <div v-else class="history-table">
      <table>
        <thead>
          <tr><th>Started</th><th>Outcome</th><th>Inputs</th><th>From the run before</th><th></th></tr>
        </thead>
        <tbody>
          <tr v-for="(r, i) in rows" :key="r.id" :class="{ sel: isOpen(r) }">
            <td>
              <button class="row-link strong" :title="r.id" :disabled="isOpen(r)" @click="open(r)">{{ fmtRunTime(r.inserted_at) }}</button>
              <span v-if="isOpen(r)" class="pill ok">Open</span>
              <span v-if="i === 0" class="pill neutral">Latest</span>
              <div class="sub-line mono">{{ shortId(r.id) }} · {{ fmtElapsed(r.elapsed_ms) }}</div>
            </td>
            <td>
              <span :class="['dot', r.status === 'completed' ? 'ok' : r.status === 'failed' ? 'bad' : 'run']"></span>
              <span :title="r.error ?? undefined">{{ outcome(r) }}</span>
            </td>
            <td class="inputs">
              {{ inputs(r) }}
              <div class="sub-line">
                {{ r.inputs.spacecraft_design ? `${r.inputs.spacecraft_design} · ` : "" }}orbital_dynamics {{ r.library_version ?? "—" }} ·
                <a :href="`/runs/${r.id}/artifacts/inputs`">inputs</a>
              </div>
            </td>
            <td class="wrap">{{ changed(r) }}</td>
            <td class="actions-cell">
              <button v-if="!isOpen(r)" class="btn" @click="open(r)">Open</button>
              <button
                v-if="canCompare(r)"
                class="btn"
                :aria-pressed="store.compare?.id === r.id"
                title="Compare the open run's plan with this run's"
                @click="compare(r)"
              >
                {{ store.compare?.id === r.id ? "Comparing" : "Compare" }}
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
