<script setup lang="ts">
import { computed } from "vue"
import { pretty, type Fact } from "../../records"

const props = defineProps<{ id: string; text: string }>()
const emit = defineEmits<{ change: [value: string] }>()
const fact = computed<Fact | null>(() => {
  try { return JSON.parse(props.text) } catch { return null }
})
function setValue(raw: string) {
  if (!fact.value) return
  emit("change", pretty({ ...fact.value, value: raw === "" ? null : Number(raw) }))
}
function setBasis(basis: string) {
  if (!fact.value) return
  emit("change", pretty({ ...fact.value, source: { ...fact.value.source, basis } }))
}
</script>

<template>
  <div class="fact">
    <strong>{{ id }}</strong>
    <template v-if="fact?.type === 'quantity' && 'value' in fact">
      <label>Value ({{ fact.unit }})
        <input type="number" step="any" :value="fact.value" @change="setValue(($event.target as HTMLInputElement).value)" />
      </label>
      <label v-if="fact.source?.transcription === 'assumed'">Basis
        <input :value="fact.source.basis" @change="setBasis(($event.target as HTMLInputElement).value)" />
      </label>
    </template>
    <details :open="fact?.type !== 'quantity' || !('value' in fact)">
      <summary>Fact, conditions and source (JSON)</summary>
      <textarea :aria-label="id + ' JSON'" :value="text" rows="12" spellcheck="false" @input="emit('change', ($event.target as HTMLTextAreaElement).value)" />
    </details>
  </div>
</template>

<style scoped>
.fact { display: grid; gap: 6px; margin-bottom: 6px; line-height: 1.5; min-width: 0 }
summary { cursor: pointer; color: var(--fg2) }
label, details { min-width: 0 }
input, textarea { display: block; box-sizing: border-box; width: 100%; border: 1px solid var(--line); border-radius: 4px; background: var(--bg); padding: 6px; color: var(--fg) }
textarea { resize: vertical; font: 11px/1.5 var(--font-mono) }
</style>
