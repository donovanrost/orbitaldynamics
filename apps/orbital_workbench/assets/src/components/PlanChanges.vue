<script setup lang="ts">
import { computed } from "vue"
import { store, select } from "../store"
import { requestState, stageMeta, type RequestState } from "../domain"
import { fmtT, humanize } from "../format"

const run = computed(() => store.run)
const inspect = (id: string) => select({ kind: "request", id }, { inspect: true })
const rows = computed(() => {
  const r = run.value
  if (!r?.stages.length) return []
  const i = store.stage
  const desc = (s: RequestState) =>
    s.act
      ? `${humanize(s.status)} · ${s.act.asset} at ${fmtT(s.act.start - r.epoch_s)}`
      : humanize(s.status) + (s.reasons.length ? ` · ${s.reasons.map(humanize).join(", ").toLowerCase()}` : "")
  return r.requests.map((q) => {
    const a = requestState(r, i, q.id)
    const b = i ? requestState(r, i - 1, q.id) : null
    let change = "No change"
    let tone = ""
    if (!b) [change, tone] = a.status === "scheduled" ? ["Scheduled", "gain"] : ["Not scheduled", "lost"]
    else if (a.status === "completed" && b.status !== "completed") [change, tone] = ["Executed", "done"]
    else if (a.status === b.status && a.act?.asset === b.act?.asset && a.act?.start === b.act?.start)
      change = a.reasons.join() === b.reasons.join() ? "No change" : "New reason"
    else if (a.status === "scheduled" && b.status !== "scheduled") [change, tone] = ["Recovered", "gain"]
    else if (a.status !== "scheduled" && b.status === "scheduled") [change, tone] = ["Dropped", "lost"]
    else change = "Moved"
    return { id: q.id, change, tone, before: b ? desc(b) : "—", after: desc(a) }
  })
})
const subtitle = computed(() => {
  const r = run.value
  if (!r?.stages.length) return ""
  const i = store.stage
  const stage = r.stages[i]
  if (i === 0)
    return `${stage.activities.length} of ${stage.requests.length} requests scheduled.${r.stages.length > 1 ? " Pick a later stage to see what each scenario step changed." : ""}`
  const meta = stageMeta(r, i)
  return `Changes from “${r.stages[i - 1].name}” · ${humanize(meta.kind)} step${meta.asOf != null ? ` as of ${fmtT(meta.asOf - r.epoch_s)}` : ""}`
})
</script>

<template>
  <section class="diff">
    <template v-if="run?.stages.length">
      <h2>{{ run.stages[store.stage].name }}</h2>
      <p class="sub">{{ subtitle }}</p>
      <div class="diff-row head"><span>Request</span><span>Change</span><span>Before</span><span>After</span></div>
      <div v-for="r in rows" :key="r.id" class="diff-row" @click="inspect(r.id)">
        <button class="row-link mono" @click.stop="inspect(r.id)">{{ r.id }}</button><span :class="['chg', r.tone]">{{ r.change }}</span><span>{{ r.before }}</span><span>{{ r.after }}</span>
      </div>
    </template>
    <p v-else class="sub">Plan changes appear once a run completes.</p>
  </section>
</template>
