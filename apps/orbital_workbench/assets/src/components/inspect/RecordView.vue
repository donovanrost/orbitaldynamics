<script setup lang="ts">
import type { Detail, Issue } from "../../records"
import { pretty, fieldIssues } from "../../records"
import Section from "../Section.vue"

defineProps<{ detail: Detail; issues: Issue[] }>()
</script>

<template>
  <Section title="Record" :aside="'Revision ' + detail.record.record_revision">
    <div class="props">
      <span class="k">Part</span><span>{{ detail.record.part.manufacturer }} · {{ detail.record.part.part_number }}</span>
      <span class="k">History</span><span>{{ detail.history.join(" · ") }}</span>
      <span class="k">Curated by</span><span>{{ detail.record.curation.transcribed_by }} · {{ detail.record.curation.transcribed_on }}</span>
      <p v-if="detail.record.notes" class="note full">{{ detail.record.notes }}</p>
    </div>
  </Section>
  <Section title="Measurements and sources" :aside="Object.keys(detail.record.facts).length">
    <article v-for="(fact,id) in detail.record.facts" :key="id">
      <strong>{{ id }}</strong>
      <div class="reading">{{ fact.value ?? pretty(fact.points ?? { min: fact.min, typ: fact.typ, max: fact.max }) }} {{ fact.unit }}</div>
      <div>{{ fact.property }} · {{ fact.source.transcription }}</div>
      <div v-if="fact.source.document">
        <b>{{ detail.record.documents[fact.source.document]?.title }}</b>
        · {{ detail.record.documents[fact.source.document]?.revision }} · {{ detail.record.documents[fact.source.document]?.origin }}
      </div>
      <template v-for="(v,k) in fact.source" :key="k">
        <div v-if="k !== 'document' && k !== 'transcription'">{{ k }} · {{ typeof v === 'object' ? pretty(v) : v }}</div>
      </template>
      <div v-if="fact.conditions">Conditions <pre>{{ pretty(fact.conditions) }}</pre></div>
      <div v-if="fact.tolerance">Tolerance {{ pretty(fact.tolerance) }}</div>
      <p v-if="!detail.fidelity.bindings.length" class="note">No binding selected</p>
      <div v-for="binding in detail.fidelity.bindings" :key="binding.model.variant" class="note">{{ binding.model.variant }} · {{ binding.facts[id]?.usage }}</div>
      <p v-for="i in fieldIssues(issues,'facts.' + id)" :key="i.path" role="alert">{{ i.path }} · {{ i.message }}</p>
    </article>
  </Section>
  <Section title="Model fidelity">
    <article v-for="option in detail.options" :key="option.model.variant">
      <strong>{{ option.model.variant }}</strong> · {{ option.status }}
      <div>{{ option.model.id }}</div>
      <p v-if="option.missing.length">Missing {{ option.missing.join(", ") }}</p>
      <div v-for="(sel,name) in detail.selections[option.model.variant]" :key="name">{{ name }} ← {{ sel.fact }} ({{ sel.statistic }}, {{ sel.unit }})</div>
      <details v-if="option.not_represented.length">
        <summary>Model limitations</summary>
        <p v-for="e in option.not_represented" :key="e.id">{{ e.description }}</p>
      </details>
    </article>
  </Section>
  <Section title="Documents and curation" :open="false">
    <article><pre>{{ pretty(detail.record.documents) }}</pre><pre>{{ pretty(detail.record.curation) }}</pre></article>
  </Section>
</template>

<style scoped>
article { padding: 10px 14px; border-bottom: 1px solid var(--line); line-height: 1.6; overflow-wrap: anywhere; color: var(--fg2) }
strong,.reading { color: var(--fg) }
.reading { font: 14px var(--font-mono); margin: 5px 0 }
pre { white-space: pre-wrap; font-size: 11px; margin: 3px 0 }
summary { cursor: pointer; color: var(--fg3) }
</style>
