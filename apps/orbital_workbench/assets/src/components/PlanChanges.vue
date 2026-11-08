<script setup lang="ts">
import { computed, ref } from "vue"
import { store, select, isSelected, loadComparison, studyRuns } from "../store"
import { requestState, stageMeta, statusLabel, type RequestState } from "../domain"
import { fmtRunTime, fmtT, humanize } from "../format"
import type { RunDetail } from "../types"

const run = computed(() => store.run)
// Selecting a change keeps this list, moves the playhead to the request's service and shows its decision.
const inspect = (id: string) => select({ kind: "request", id }, { inspect: true, reveal: true })

// The baseline is another run of the same study when one is chosen, otherwise the previous stage.
const others = computed(() => studyRuns(store.openStudyId).filter((r) => r.status === "completed" && r.id !== run.value?.id))
const baselineId = computed({
  get: () => store.compare?.id ?? "",
  set: (id: string) => loadComparison(id || null),
})
const base = computed<{ run: RunDetail; stage: number } | null>(() => {
  const r = run.value
  if (!r?.stages.length) return null
  const c = store.compare
  if (c?.stages.length) return { run: c, stage: Math.min(store.stage, c.stages.length - 1) }
  return store.stage > 0 ? { run: r, stage: store.stage - 1 } : null
})

// Most consequential first; unchanged rows fold away.
const ORDER = ["Recovered", "Dropped", "Executed", "Moved", "Added", "Removed", "New reason", "Scheduled", "Not scheduled", "No change"]
const TONE: Record<string, string> = { Recovered: "gain", Scheduled: "gain", Added: "gain", Dropped: "lost", "Not scheduled": "lost", Removed: "lost", Executed: "done" }

const desc = (r: RunDetail, s: RequestState) =>
  s.act
    ? `${statusLabel(s.status)} · ${s.act.asset} at ${fmtT(s.act.start - r.epoch_s)}`
    : statusLabel(s.status) + (s.reasons.length ? ` · ${s.reasons.map(humanize).join(", ").toLowerCase()}` : "")

const rows = computed(() => {
  const r = run.value
  if (!r?.stages.length) return []
  const b = base.value
  const ids = [...new Set([...r.requests.map((q) => q.id), ...(b?.run.requests.map((q) => q.id) ?? [])])]
  const out = ids.map((id) => {
    const inNow = r.requests.some((q) => q.id === id)
    const inBase = !!b?.run.requests.some((q) => q.id === id)
    const a = inNow ? requestState(r, store.stage, id) : null
    const p = b && inBase ? requestState(b.run, b.stage, id) : null
    let change: string
    if (!b) change = a!.status === "scheduled" ? "Scheduled" : "Not scheduled"
    else if (!a) change = "Removed"
    else if (!p) change = "Added"
    else if (a.status === "completed" && p.status !== "completed") change = "Executed"
    else if (a.status === p.status && a.act?.asset === p.act?.asset && a.act?.start === p.act?.start)
      change = a.reasons.join() === p.reasons.join() ? "No change" : "New reason"
    else if (a.status === "scheduled" && p.status !== "scheduled") change = "Recovered"
    else if (a.status !== "scheduled" && p.status === "scheduled") change = "Dropped"
    else change = "Moved"
    return { id, change, tone: TONE[change] ?? "", before: p ? desc(b!.run, p) : "—", after: a ? desc(r, a) : "—" }
  })
  return out.sort((x, y) => ORDER.indexOf(x.change) - ORDER.indexOf(y.change))
})
const counts = computed(() => {
  const m = new Map<string, number>()
  for (const r of rows.value) m.set(r.change, (m.get(r.change) ?? 0) + 1)
  return [...m].map(([change, n]) => ({ change, n, tone: TONE[change] ?? "" }))
})
const unchanged = computed(() => rows.value.filter((r) => r.change === "No change").length)
const showUnchanged = ref(false)
const visible = computed(() => (showUnchanged.value ? rows.value : rows.value.filter((r) => r.change !== "No change")))

const subtitle = computed(() => {
  const r = run.value
  const b = base.value
  if (!r?.stages.length) return ""
  if (!b) return r.stages.length > 1 ? "The first plan. Pick a later stage, or compare with another run." : "The first plan. Compare it with another run of this study."
  if (b.run.id !== r.id) return `Compared with “${b.run.stages[b.stage].name}” in the run from ${fmtRunTime(b.run.inserted_at)}.`
  const meta = stageMeta(r, store.stage)
  return `Changes from “${r.stages[b.stage].name}” · ${humanize(meta.kind)} step${meta.asOf != null ? ` as of ${fmtT(meta.asOf - r.epoch_s)}` : ""}`
})
const lower = (s: string) => s.toLowerCase()
</script>

<template>
  <section class="diff">
    <template v-if="run?.stages.length">
      <div class="diff-head">
        <div>
          <h2>{{ run.stages[store.stage].name }}</h2>
          <p class="sub">{{ subtitle }}</p>
        </div>
        <label v-if="others.length" class="diff-base">
          <span>Compare with</span>
          <select v-model="baselineId" class="select">
            <option value="">{{ store.stage > 0 ? "Previous stage" : "Nothing (first plan)" }}</option>
            <option v-for="o in others" :key="o.id" :value="o.id">Run from {{ fmtRunTime(o.inserted_at) }}</option>
          </select>
        </label>
      </div>
      <p class="diff-sum">
        <template v-for="(c, i) in counts" :key="c.change"
          ><span v-if="i" class="dot-sep"> · </span><b :class="['chg', c.tone]">{{ c.n }} {{ c.change === "No change" ? "unchanged" : lower(c.change) }}</b></template
        >
      </p>
      <div v-if="visible.length" class="diff-row head"><span>Request</span><span>Change</span><span>Before</span><span>After</span></div>
      <div v-for="r in visible" :key="r.id" :class="['diff-row', { sel: isSelected('request', r.id) }]" @click="inspect(r.id)">
        <button class="row-link mono" :aria-current="isSelected('request', r.id) || undefined" @click.stop="inspect(r.id)">{{ r.id }}</button
        ><span :class="['chg', r.tone]">{{ r.change }}</span><span v-if="base" class="was">{{ r.before }}</span><span class="now">{{ r.after }}</span>
      </div>
      <button v-if="unchanged && unchanged < rows.length" class="btn diff-more" :aria-expanded="showUnchanged" @click="showUnchanged = !showUnchanged">
        {{ showUnchanged ? "Hide" : "Show" }} {{ unchanged }} unchanged
      </button>
      <p v-else-if="unchanged === rows.length && !showUnchanged" class="sub">
        Nothing changed. <button class="row-link link" @click="showUnchanged = true">Show all {{ unchanged }} requests</button>
      </p>
    </template>
    <p v-else class="sub">Plan changes appear once a run completes.</p>
  </section>
</template>
