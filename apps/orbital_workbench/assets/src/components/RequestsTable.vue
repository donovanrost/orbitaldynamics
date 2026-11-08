<script setup lang="ts">
import { computed } from "vue"
import { store, select, isSelected } from "../store"
import { requestState, statusLabel, statusTone, assetToken, isServed } from "../domain"
import { fmtNum, fmtT, humanize } from "../format"
import type { RequestFilter } from "../types"

const run = computed(() => store.run!)
const all = computed(() => run.value.requests.map((r) => ({ r, s: requestState(run.value, store.stage, r.id) })))
const served = computed(() => all.value.filter(({ s }) => isServed(s.status)).length)
const filters = computed<{ id: RequestFilter; label: string; n: number }[]>(() => [
  { id: "all", label: "All", n: all.value.length },
  { id: "scheduled", label: "Scheduled", n: served.value },
  { id: "unscheduled", label: "Not scheduled", n: all.value.length - served.value },
])
const rows = computed(() => {
  const f = store.requestFilter
  return f === "all" ? all.value : all.value.filter(({ s }) => isServed(s.status) === (f === "scheduled"))
})
const inspect = (id: string) => select({ kind: "request", id }, { reveal: true, inspect: true })
</script>

<template>
  <section class="rq">
    <div class="tbl-bar" role="group" aria-label="Show requests">
      <button v-for="f in filters" :key="f.id" class="seg" :aria-pressed="store.requestFilter === f.id" @click="store.requestFilter = f.id">
        {{ f.label }}<span class="n">{{ f.n }}</span>
      </button>
    </div>
    <div class="table-wrap">
      <table>
        <thead>
          <tr><th>Request</th><th>Status</th><th>Target</th><th>Window</th><th>Assigned</th><th>Start</th><th>Value</th><th>Opps</th><th>Reasons</th></tr>
        </thead>
        <tbody>
          <tr v-for="{ r, s } in rows" :key="r.id" :class="{ sel: isSelected('request', r.id) }" @click="inspect(r.id)">
            <td class="strong"><button class="row-link" :aria-current="isSelected('request', r.id) || undefined" @click.stop="inspect(r.id)">{{ r.id }}</button></td>
            <td><span :class="['pill', statusTone(s.status)]">{{ statusLabel(s.status) }}</span></td>
            <td>{{ r.target }}</td>
            <td class="mono">{{ fmtT(r.start - run.epoch_s) }}–{{ fmtT(r.end - run.epoch_s) }}</td>
            <td>
              <span v-if="s.act" class="st"><span class="swatch" :style="{ background: `var(${assetToken(run, s.act.asset)})` }"></span>{{ s.act.asset }}</span>
              <template v-else>—</template>
            </td>
            <td class="mono">{{ s.act ? fmtT(s.act.start - run.epoch_s) : "—" }}</td>
            <td class="mono">{{ fmtNum(r.value) }}</td>
            <td class="mono">{{ s.opps ?? "—" }}</td>
            <td>{{ s.reasons.map(humanize).join(", ") }}</td>
          </tr>
          <tr v-if="!rows.length" class="empty">
            <td colspan="9">{{ store.requestFilter === "scheduled" ? "No requests are scheduled in this stage." : "Every request is scheduled in this stage." }}</td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
