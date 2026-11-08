<script setup lang="ts">
import { computed, ref } from "vue"
import { store, select, setTime } from "../store"
import { eventIndex, eventToken } from "../domain"
import { describeLimits } from "../events"
import { fmtNum, fmtT, humanize } from "../format"
import type { OrbitEvent } from "../types"

// Every event in the run, from any detector, in one sortable list.
const run = computed(() => store.run!)
const filter = ref("")
const types = computed(() => run.value.event_types ?? [])
const typeOf = (id: string) => types.value.find((t) => t.id === id)
const rows = computed(() => {
  const all = [...eventIndex(run.value).byType.values()].flat().sort((a, b) => a.start - b.start)
  const scoped = store.sel.kind === "asset" ? all.filter((e) => e.asset === (store.sel as { id: string }).id) : all
  return filter.value ? scoped.filter((e) => e.type === filter.value) : scoped
})
// Moves only the playhead; the row itself also selects the event's spacecraft.
const jump = (abs: number) => setTime(abs - run.value.epoch_s)
const open = (e: OrbitEvent) => {
  setTime(e.start - run.value.epoch_s)
  if (e.asset) select({ kind: "asset", id: e.asset })
}
</script>

<template>
  <section>
    <div v-if="!types.length" class="pane-empty">This run predates event detection. Run the study again to compute its events.</div>
    <div v-else class="table-wrap">
      <table>
        <thead>
          <tr>
            <th>
              <select v-model="filter" class="select ev-filter" aria-label="Filter by event type">
                <option value="">All events ({{ run.events.length }})</option>
                <option v-for="t in types" :key="t.id" :value="t.id">{{ t.label }} ({{ t.count }})</option>
              </select>
            </th>
            <th>Spacecraft</th><th>Station</th><th>Start</th><th>End</th><th>Duration</th><th>Direction</th><th>Source</th>
          </tr>
        </thead>
        <tbody>
          <tr v-for="(e, i) in rows.slice(0, 2000)" :key="i" @click="open(e)">
            <td class="strong"><span class="swatch" :style="{ background: `var(${eventToken(typeOf(e.type) ?? { color: '' })})` }"></span> {{ typeOf(e.type)?.label ?? e.type }}</td>
            <td>{{ e.asset ?? "—" }}</td>
            <td>{{ e.station ?? "—" }}</td>
            <td><button class="row-link mono" :aria-label="`Jump to ${fmtT(e.start - run.epoch_s)}`" title="Jump to time" @click.stop="jump(e.start)">{{ fmtT(e.start - run.epoch_s) }}</button></td>
            <td>
              <button v-if="e.end != null" class="row-link mono" :aria-label="`Jump to ${fmtT(e.end - run.epoch_s)}`" title="Jump to time" @click.stop="jump(e.end)">{{ fmtT(e.end - run.epoch_s) }}</button>
              <span v-else class="mono">—</span>
            </td>
            <td class="mono">{{ e.end != null ? `${fmtNum(e.end - e.start)} s` : "instant" }}</td>
            <td>{{ e.direction ? humanize(e.direction) : "—" }}</td>
            <td>{{ typeOf(e.type) ? describeLimits(typeOf(e.type)!) : "" }}</td>
          </tr>
          <tr v-if="!rows.length"><td colspan="8">No events{{ store.sel.kind === "asset" ? " for this spacecraft" : "" }}{{ filter ? " of this type" : "" }}.</td></tr>
          <tr v-if="rows.length > 2000"><td colspan="8">Showing the first 2,000 of {{ rows.length.toLocaleString() }} events. Filter by type or select a spacecraft to narrow the list.</td></tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
