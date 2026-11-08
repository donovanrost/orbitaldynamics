<script setup lang="ts">
import { computed } from "vue"
import Icon from "./Icon.vue"
import { store, openStudy, setStage, reviewing, editMission, backToReview, latestRun, showMenu } from "../store"
import { fmtRunTime, fmtT } from "../format"

// Which run, which stage, and when: kept together and visible while reviewing.
const run = computed(() => (store.run?.study_id === store.openStudyId ? store.run : null))
const study = computed(openStudy)
const review = computed(reviewing)
const stages = computed(() => run.value?.stages ?? [])
const older = computed(() => !!run.value && latestRun()?.id !== run.value.id)
function stageMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  showMenu(r.left, r.bottom + 4, stages.value.map((s, i) => ({ label: `${i === store.stage ? "✓" : " "} ${i + 1}  ${s.name}`, run: () => setStage(i) })))
}
const canEdit = computed(() => !!study.value && (!!study.value.document || study.value.editable))
</script>

<template>
  <div v-if="run && review" class="ctx" aria-label="Run under review">
    <button class="ctx-run" title="Every run of this study" @click="store.view = 'runs'">
      <span class="k">Run</span> {{ fmtRunTime(run.inserted_at) }}<span v-if="older" class="older">older</span>
    </button>
    <template v-if="stages.length > 1">
      <span class="ctx-sep"></span>
      <button class="tbtn icon ctx-step" title="Previous stage ([)" :disabled="store.stage === 0" @click="setStage(store.stage - 1)"><Icon name="prev" /></button>
      <button class="ctx-stage" aria-haspopup="menu" :title="`${stages[store.stage].name} · choose a stage`" @click="stageMenu">
        <span class="mono">{{ store.stage + 1 }}/{{ stages.length }}</span><span class="nm">{{ stages[store.stage].name }}</span><Icon name="chev" />
      </button>
      <button class="tbtn icon ctx-step" title="Next stage (])" :disabled="store.stage === stages.length - 1" @click="setStage(store.stage + 1)"><Icon name="next" /></button>
    </template>
    <span class="ctx-sep"></span>
    <span class="ctx-t mono" title="Playhead">{{ fmtT(store.t) }}</span>
    <button v-if="canEdit" class="btn sm primary ctx-edit" @click="editMission()">Edit mission</button>
  </div>
  <div v-else-if="store.editing && study" class="ctx editing">
    <span class="ctx-mode">Editing mission</span>
    <span v-if="run" class="ctx-ref">against run {{ fmtRunTime(run.inserted_at) }}</span>
    <button v-if="run?.status === 'completed'" class="btn sm ctx-edit" @click="backToReview">Back to review</button>
  </div>
</template>
