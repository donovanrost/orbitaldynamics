<script setup lang="ts">
import { computed } from "vue"
import { store, setDraft } from "../store"

const props = withDefaults(
  defineProps<{ draftKey: string; field: string; label: string; value: string | number | null | undefined; unit?: string; type?: "number" | "text" }>(),
  { unit: "", type: "number" },
)
const original = computed(() => (props.value == null ? "" : String(props.value)))
const changed = computed(() => props.field in (store.drafts[props.draftKey] ?? {}))
const current = computed(() => (changed.value ? store.drafts[props.draftKey][props.field] : original.value))
const id = computed(() => `f-${props.draftKey}-${props.field}`.replace(/[^\w-]/g, "-"))
const update = (e: Event) => setDraft(props.draftKey, props.field, (e.target as HTMLInputElement).value, original.value)
</script>

<template>
  <label class="k" :for="id">{{ label }}</label>
  <span :class="['inp', { changed }]">
    <input :id="id" :type="type" :step="type === 'number' ? 'any' : undefined" :value="current" @input="update" />
    <em v-if="unit">{{ unit }}</em>
  </span>
</template>
