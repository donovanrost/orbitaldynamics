<script setup lang="ts">
import { computed } from "vue"
import { store, select, isSelected } from "../store"
import { requestState, statusLabel, statusTone, assetToken } from "../domain"
import { fmtNum, fmtT, humanize } from "../format"

const run = computed(() => store.run!)
const rows = computed(() => run.value.requests.map((r) => ({ r, s: requestState(run.value, store.stage, r.id) })))
</script>

<template>
  <section>
    <div class="table-wrap">
      <table>
        <thead>
          <tr><th>Request</th><th>Target</th><th>Window</th><th>Status</th><th>Assigned</th><th>Start</th><th>Value</th><th>Opps</th><th>Reasons</th></tr>
        </thead>
        <tbody>
          <tr v-for="{ r, s } in rows" :key="r.id" :class="{ sel: isSelected('request', r.id) }" @click="select({ kind: 'request', id: r.id }, { reveal: true })">
            <td class="strong">{{ r.id }}</td>
            <td>{{ r.target }}</td>
            <td class="mono">{{ fmtT(r.start - run.epoch_s) }}–{{ fmtT(r.end - run.epoch_s) }}</td>
            <td><span :class="['pill', statusTone(s.status)]">{{ statusLabel(s.status) }}</span></td>
            <td>
              <span v-if="s.act" class="st"><span class="swatch" :style="{ background: `var(${assetToken(run, s.act.asset)})` }"></span>{{ s.act.asset }}</span>
              <template v-else>—</template>
            </td>
            <td class="mono">{{ s.act ? fmtT(s.act.start - run.epoch_s) : "—" }}</td>
            <td class="mono">{{ fmtNum(r.value) }}</td>
            <td class="mono">{{ s.opps ?? "—" }}</td>
            <td>{{ s.reasons.map(humanize).join(", ") }}</td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
