<script setup lang="ts">
// Save/revert while a mission has pending edits; otherwise duplicate and delete this item.
import { computed } from "vue"
import { store, hasDraft, saveStudy, revertItem, addMissionItem, deleteMissionItem } from "../../store"
import { cannotDelete, itemDrafted, type ItemKind } from "../../mission"

const props = defineProps<{ studyId: string; kind: ItemKind; id: string }>()
const key = computed(() => `study:${props.studyId}`)
const doc = computed(() => store.studies.find((s) => s.id === props.studyId)?.document)
const blocked = computed(() => (doc.value ? cannotDelete(doc.value, props.kind, props.id) : null))
</script>

<template>
  <div class="actions">
    <template v-if="hasDraft(key)">
      <button class="btn primary" :disabled="store.saving" @click="saveStudy(studyId)">Save mission</button>
      <button v-if="itemDrafted(store.drafts[key], kind, id)" class="btn" @click="revertItem(studyId, kind, id)">Revert</button>
    </template>
    <template v-else>
      <button class="btn" :disabled="store.saving" @click="addMissionItem(studyId, kind, { from: id })">Duplicate</button>
      <button class="btn" :disabled="store.saving || !!blocked" :title="blocked ?? ''" @click="deleteMissionItem(studyId, kind, id)">Delete</button>
    </template>
    <slot />
  </div>
</template>
