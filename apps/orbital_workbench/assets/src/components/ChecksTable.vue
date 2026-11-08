<script setup lang="ts">
import { computed } from "vue"
import { store, select, isSelected } from "../store"
import { assetToken } from "../domain"
import { checkLabel, humanize } from "../format"

const run = computed(() => store.run!)
const stage = computed(() => run.value.stages[store.stage])
const inspect = (id: string) => select({ kind: "request", id }, { reveal: true, inspect: true })
const keys = computed(() => [...new Set(run.value.stages.flatMap((s) => s.analyses.flatMap((a) => Object.keys(a.failed))))].sort())
</script>

<template>
  <section>
    <div class="table-wrap">
      <table>
        <thead>
          <tr>
            <th>Request</th><th>Spacecraft</th><th>Analysis</th><th>Eligible samples</th>
            <th v-for="k in keys" :key="k">Failed · {{ checkLabel(k) }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="a in stage.analyses" :key="a.asset + a.req" :class="{ sel: isSelected('request', a.req) }" @click="inspect(a.req)">
            <td class="strong"><button class="row-link" :aria-current="isSelected('request', a.req) || undefined" @click.stop="inspect(a.req)">{{ a.req }}</button></td>
            <td><span class="st"><span class="swatch" :style="{ background: `var(${assetToken(run, a.asset)})` }"></span>{{ a.asset }}</span></td>
            <td>{{ humanize(a.status) }}</td>
            <td class="mono"><span class="bar"><i :style="{ width: `${a.n ? (a.ok / a.n) * 100 : 0}%` }"></i></span>{{ a.ok }} / {{ a.n }}</td>
            <td v-for="k in keys" :key="k" class="mono">{{ a.failed[k] ?? 0 }}</td>
          </tr>
          <tr v-if="!stage.analyses.length">
            <td :colspan="4 + keys.length">Every request is closed in this stage, so no sampled checks ran.</td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
