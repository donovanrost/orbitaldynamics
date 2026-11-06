<script setup lang="ts">
import { computed } from "vue"
import { store } from "../store"
import { planValue, stageMeta } from "../domain"
import { fmtElapsed, fmtNum, fmtT, fmtUTC, humanize, shortId } from "../format"

type Line = { level: "info" | "warn" | "ok" | "error"; source: string; text: string }

const lines = computed<Line[]>(() => {
  const r = store.run
  if (!r) return []
  const out: Line[] = []
  const add = (level: Line["level"], source: string, text: string) => out.push({ level, source, text })
  add("info", "run", `${shortId(r.id)} · ${r.name} · library ${r.library_version ?? "?"}${r.captured_at ? ` · inputs captured ${r.captured_at}` : ""}`)
  add("info", "prepare", `${r.mission.mission_id ?? "mission"} · ${r.assets.length} spacecraft · ${r.requests.length} requests · epoch ${fmtUTC(r.epoch_s)} · ${r.duration_s} s`)
  r.stages.forEach((s, i) => {
    const meta = stageMeta(r, i)
    const src = r.stages.length > 1 ? `stage ${i + 1}` : "plan"
    if (i > 0) add("info", src, `${meta.kind} ${meta.id}${meta.asOf != null ? ` · as of ${fmtT(meta.asOf - r.epoch_s)}` : ""}`)
    for (const o of meta.outages) add("warn", src, `outage ${o.id} on ${o.asset}: ${o.scope.join(", ")} unavailable ${fmtT(o.start - r.epoch_s)}–${fmtT(o.end - r.epoch_s)}`)
    add("info", src, `planning ${s.status ?? "complete"} · ${s.activities.length} scheduled of ${s.requests.length} open · plan value ${fmtNum(planValue(s))}`)
    for (const q of s.requests.filter((q) => q.reasons.length)) add("warn", src, `${q.id} ${q.status}: ${q.reasons.map(humanize).join(", ").toLowerCase()}`)
  })
  if (r.operations) {
    const ex = r.operations.execution
    add(r.operations.verification === "passed" ? "ok" : "warn", "verify", `verification ${r.operations.verification} · ${ex.simulated_completion_count ?? 0} services completed · simulated value ${fmtNum(ex.simulated_completed_value)}`)
  }
  if (r.status === "completed") add("ok", "run", `completed in ${fmtElapsed(r.elapsed_ms)}`)
  else if (r.status === "failed") add("error", "run", `${r.phase}: ${r.error ?? "no error recorded"}`)
  else add("info", "run", `${r.status} · ${r.phase}`)
  return out
})
</script>

<template>
  <section>
    <div class="log">
      <div v-for="(l, i) in lines" :key="i"><span :class="['lv', l.level]">{{ l.level }}</span><span class="src">{{ l.source }}</span>{{ l.text }}</div>
    </div>
  </section>
</template>
