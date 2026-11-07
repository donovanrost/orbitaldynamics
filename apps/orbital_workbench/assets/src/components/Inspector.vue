<script setup lang="ts">
import { computed } from "vue"
import { store } from "../store"
import StudyInspector from "./inspect/StudyInspector.vue"
import AssetInspector from "./inspect/AssetInspector.vue"
import RequestInspector from "./inspect/RequestInspector.vue"
import RunInspector from "./inspect/RunInspector.vue"
import DesignInspector from "./inspect/DesignInspector.vue"
import ComponentInspector from "./inspect/ComponentInspector.vue"

const sel = computed(() => store.sel)
const valid = computed(() => {
  const s = sel.value
  const run = store.run
  switch (s.kind) {
    case "study": return store.studies.some((x) => x.id === s.id)
    case "asset": return !!run?.assets.some((a) => a.id === s.id)
    case "request": return !!run?.requests.some((r) => r.id === s.id)
    case "run": return run?.id === s.id
    case "design": return store.spacecraft.some((c) => c.id === s.id)
    case "component": return store.components.some((c) => c.id === s.id)
    default: return false
  }
})
</script>

<template>
  <div class="pane-head"><span class="pane-title">Inspector</span></div>
  <div class="scroll">
    <div class="insp">
      <template v-if="valid && sel.kind !== 'none'">
        <StudyInspector v-if="sel.kind === 'study'" :id="sel.id" :key="`s-${sel.id}`" />
        <AssetInspector v-else-if="sel.kind === 'asset'" :id="sel.id" />
        <RequestInspector v-else-if="sel.kind === 'request'" :id="sel.id" />
        <RunInspector v-else-if="sel.kind === 'run'" />
        <DesignInspector v-else-if="sel.kind === 'design'" :id="sel.id" :key="`d-${sel.id}`" />
        <ComponentInspector v-else-if="sel.kind === 'component'" :id="sel.id" :key="`c-${sel.id}`" />
      </template>
      <p v-else class="empty">Select a study, spacecraft, request or run to inspect it.</p>
    </div>
  </div>
</template>
