<script setup lang="ts">
import { computed } from "vue"
import { store, openStudy, backToReview } from "../store"
import { applyDrafts, documentChanges } from "../mission"
import { fmtRunTime } from "../format"

// The mission editor's compact header: the run being edited against, and what now differs from it.
const study = computed(openStudy)
const reference = computed(() => (store.run?.study_id === study.value?.id && store.run?.status === "completed" ? store.run : null))
const changes = computed<string[] | null>(() => {
  const s = study.value
  const runDoc = reference.value?.document
  if (!s?.document || !runDoc) return null
  let now = s.document
  try {
    now = applyDrafts(s.document, store.drafts[`study:${s.id}`]).doc
  } catch {
    // An edit that doesn't parse yet: compare the saved document.
  }
  return documentChanges(runDoc, now)
})
</script>

<template>
  <div class="edit-ref">
    <div class="edit-ref-top">
      <span class="edit-ref-mode">Editing the current mission</span>
      <button v-if="reference" class="btn sm" @click="backToReview">Back to review</button>
    </div>
    <p v-if="reference">
      Reference: run from {{ fmtRunTime(reference.inserted_at) }}.
      <template v-if="changes === null && study?.document"> It predates captured mission documents, so changes can't be listed.</template>
      <template v-else-if="changes === null"> The next run will be compared with it.</template>
      <template v-else-if="!changes.length"> The mission's inputs match that run.</template>
      <template v-else> Changed since: {{ changes.join(" · ") }}.</template>
    </p>
    <p v-else>No completed run to compare with yet. Run the mission to see its plan.</p>
  </div>
</template>
