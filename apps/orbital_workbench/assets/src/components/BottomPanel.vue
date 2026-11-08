<script setup lang="ts">
import { computed } from "vue"
import Icon from "./Icon.vue"
import { store, setStage, showMenu } from "../store"
import { isServed, requestState, stageResources } from "../domain"
import TimeCanvas from "./TimeCanvas.vue"
import RequestsTable from "./RequestsTable.vue"
import ChecksTable from "./ChecksTable.vue"
import RunLog from "./RunLog.vue"
import EventsTable from "./EventsTable.vue"
import type { BottomTab } from "../types"

const run = computed(() => store.run)
const stages = computed(() => run.value?.stages ?? [])
const served = computed(() => {
  const r = run.value
  return r && stages.value.length ? r.requests.filter((q) => isServed(requestState(r, store.stage, q.id).status)).length : 0
})
const tabs: { id: BottomTab; label: string }[] = [
  { id: "timeline", label: "Timeline" },
  { id: "requests", label: "Requests" },
  { id: "battery", label: "Battery" },
  { id: "checks", label: "Checks" },
  { id: "events", label: "Events" },
  { id: "log", label: "Log" },
]
const completed = computed(() => run.value?.status === "completed" && stages.value.length > 0)

function stageMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  showMenu(r.left, r.top - 8 - stages.value.length * 28, stages.value.map((s, i) => ({ label: `${i + 1}  ${s.name}`, run: () => setStage(i) })))
}
</script>

<template>
  <div class="btabs" role="tablist">
    <button v-for="t in tabs" :key="t.id" class="btab" role="tab" :aria-selected="store.tab === t.id" @click="store.tab = t.id">
      {{ t.label }}<span v-if="t.id === 'requests' && run?.requests.length && completed" class="n">{{ served }} of {{ run.requests.length }} scheduled</span
      ><span v-if="t.id === 'events' && run?.events?.length" class="n">{{ run.events.length }}</span>
    </button>
    <div v-if="stages.length > 1" class="stage-step">
      <button class="tbtn icon" title="Previous stage ([)" @click="setStage(store.stage - 1)"><Icon name="prev" /></button>
      <button class="stage-label" aria-haspopup="menu" @click="stageMenu">
        <span class="mono">{{ store.stage + 1 }}/{{ stages.length }}</span><span class="nm">{{ stages[store.stage].name }}</span><Icon name="chev" />
      </button>
      <button class="tbtn icon" title="Next stage (])" @click="setStage(store.stage + 1)"><Icon name="next" /></button>
    </div>
  </div>
  <div class="bbody">
    <template v-if="store.tab === 'log'"><RunLog /></template>
    <div v-else-if="!completed" class="pane-empty">{{ run ? "Results appear here when the run completes." : "Run the study to see its plan." }}</div>
    <template v-else>
      <TimeCanvas v-if="store.tab === 'timeline'" kind="timeline" />
      <RequestsTable v-else-if="store.tab === 'requests'" />
      <template v-else-if="store.tab === 'battery'">
        <TimeCanvas v-if="stageResources(run!, store.stage).length" kind="battery" />
        <div v-else class="pane-empty">This study has no battery model. The operations scenario adds dynamic battery energy.</div>
      </template>
      <ChecksTable v-else-if="store.tab === 'checks'" />
      <EventsTable v-else-if="store.tab === 'events'" />
    </template>
  </div>
</template>
