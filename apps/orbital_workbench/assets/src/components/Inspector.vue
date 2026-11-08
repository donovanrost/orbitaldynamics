<script setup lang="ts">
import { computed } from "vue"
import { store, openStudy, setPanel, reviewing } from "../store"
import EditHeader from "./EditHeader.vue"
import Icon from "./Icon.vue"
import { findItem } from "../mission"
import MissionInspector from "./inspect/MissionInspector.vue"
import FleetInspector from "./inspect/FleetInspector.vue"
import TargetInspector from "./inspect/TargetInspector.vue"
import GenerateInspector from "./inspect/GenerateInspector.vue"
import StationInspector from "./inspect/StationInspector.vue"
import StationPickerInspector from "./inspect/StationPickerInspector.vue"
import StudyInspector from "./inspect/StudyInspector.vue"
import AssetInspector from "./inspect/AssetInspector.vue"
import RequestInspector from "./inspect/RequestInspector.vue"
import RunInspector from "./inspect/RunInspector.vue"
import DesignInspector from "./inspect/DesignInspector.vue"
import ComponentInspector from "./inspect/ComponentInspector.vue"

const sel = computed(() => store.sel)
const isMission = computed(() => {
  const s = sel.value
  return s.kind === "study" && !!store.studies.find((x) => x.id === s.id)?.document
})
// Review is read-only: anything that would open an editor shows the run instead.
const EDITORS = new Set(["study", "fleet", "target", "station", "generate", "pick-stations"])
const showRun = computed(() => reviewing() && EDITORS.has(sel.value.kind))
const editing = computed(() => store.workspace === "missions" && !reviewing() && !!openStudy() && EDITORS.has(sel.value.kind))
const valid = computed(() => {
  const s = sel.value
  const run = store.run
  switch (s.kind) {
    case "study": return store.studies.some((x) => x.id === s.id)
    case "asset": return !!run?.assets.some((a) => a.id === s.id)
    case "request": return !!run?.requests.some((r) => r.id === s.id) || !!findItem(openStudy()?.document, "request", s.id)
    case "generate":
    case "pick-stations": return !!openStudy()?.document
    case "fleet":
    case "station":
    case "target": return !!findItem(openStudy()?.document, s.kind, s.id)
    case "run": return run?.id === s.id
    case "design": return store.spacecraft.some((c) => c.id === s.id)
    case "component": return store.components.some((c) => c.id === s.id)
    default: return false
  }
})
</script>

<template>
  <div class="pane-head">
    <span class="pane-title">{{ editing ? "Mission editor" : "Inspector" }}</span>
    <button class="tbtn icon narrow-only" title="Close inspector" aria-label="Close inspector" @click="setPanel('right', false)"><Icon name="x" /></button>
  </div>
  <div class="scroll">
    <EditHeader v-if="editing && store.editing" />
    <div class="insp">
      <RunInspector v-if="showRun" />
      <template v-else-if="valid && sel.kind !== 'none'">
        <MissionInspector v-if="sel.kind === 'study' && isMission" :id="sel.id" :key="`m-${sel.id}`" />
        <StudyInspector v-else-if="sel.kind === 'study'" :id="sel.id" :key="`s-${sel.id}`" />
        <GenerateInspector v-else-if="sel.kind === 'generate'" :key="`g-${store.openStudyId}`" />
        <StationPickerInspector v-else-if="sel.kind === 'pick-stations'" :key="`ps-${store.openStudyId}`" />
        <FleetInspector v-else-if="sel.kind === 'fleet'" :id="sel.id" :key="`f-${sel.id}`" />
        <StationInspector v-else-if="sel.kind === 'station'" :id="sel.id" :key="`st-${sel.id}`" />
        <TargetInspector v-else-if="sel.kind === 'target'" :id="sel.id" :key="`t-${sel.id}`" />
        <AssetInspector v-else-if="sel.kind === 'asset'" :id="sel.id" />
        <RequestInspector v-else-if="sel.kind === 'request'" :id="sel.id" />
        <RunInspector v-else-if="sel.kind === 'run'" />
        <DesignInspector v-else-if="sel.kind === 'design'" :id="sel.id" :key="`d-${sel.id}`" />
        <ComponentInspector v-else-if="sel.kind === 'component'" :id="sel.id" :key="`c-${sel.id}`" />
      </template>
      <p v-else class="empty">Select a mission, spacecraft, target, request or run to inspect it.</p>
    </div>
  </div>
</template>
