<script setup lang="ts">
// The editable definition of a mission request: what to serve, where, when and for how long.
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import { store, setDraft } from "../../store"
import { fieldKey, findItem, paramLabel } from "../../mission"
import { fmtT, humanize } from "../../format"
import type { MissionRequest } from "../../types"

const props = defineProps<{ studyId: string; id: string }>()
const study = computed(() => store.studies.find((s) => s.id === props.studyId)!)
const doc = computed(() => study.value.document!)
const key = computed(() => `study:${props.studyId}`)
const r = computed(() => findItem(doc.value, "request", props.id) as MissionRequest)
const f = (...path: string[]) => fieldKey("request", props.id, ...path)
const draft = (name: string) => store.drafts[key.value]?.[f(name)]

const targetId = computed(() => draft("target") ?? r.value.target)
const pickTarget = (e: Event) => setDraft(key.value, f("target"), (e.target as HTMLSelectElement).value, r.value.target)
const rel = (abs: number) => abs - doc.value.epoch_s
const start = computed(() => Number(draft("starts_at_s") ?? rel(r.value.starts_at_s)))
const end = computed(() => Number(draft("ends_at_s") ?? rel(r.value.ends_at_s)))
const detailed = computed(() => (store.drafts[key.value]?.[fieldKey("doc", "fidelity")] ?? doc.value.fidelity) === "detailed")
const params = computed(() => Object.entries(r.value.parameters ?? {}).filter(([, v]) => typeof v === "number"))
const costs = computed(() => Object.entries(r.value.resource_costs ?? {}))
</script>

<template>
  <Section title="Definition">
    <div class="props">
      <Field :draft-key="key" :field="f('id')" label="Name" :value="r.id" type="text" />
      <label class="k" for="req-target">Target</label>
      <select id="req-target" :class="['select', { changed: draft('target') != null }]" :value="targetId" @change="pickTarget">
        <option v-for="t in doc.targets" :key="t.id" :value="t.id">{{ t.name }}</option>
      </select>
      <Field :draft-key="key" :field="f('starts_at_s')" label="Window opens" :value="rel(r.starts_at_s)" unit="s" />
      <Field :draft-key="key" :field="f('ends_at_s')" label="Window closes" :value="rel(r.ends_at_s)" unit="s" />
      <Field :draft-key="key" :field="f('duration_s')" label="Service duration" :value="r.duration_s" unit="s" />
      <Field :draft-key="key" :field="f('value')" label="Value" :value="r.value" />
      <p class="note">
        Window times are seconds after the epoch: {{ Number.isFinite(start) ? fmtT(start) : "?" }} to {{ Number.isFinite(end) ? fmtT(end) : "?" }}. The horizon ends at
        {{ fmtT(doc.duration_s) }}.
      </p>
    </div>
  </Section>
  <Section v-if="params.length" title="Model parameters" :aside="humanize(r.model)">
    <div class="props">
      <Field
        v-for="[k, v] in params"
        :key="k"
        :draft-key="key"
        :field="f('parameters', k)"
        :label="paramLabel(k).label"
        :value="v as number"
        :unit="paramLabel(k).unit"
      />
    </div>
  </Section>
  <Section v-if="costs.length" title="Fixed costs" :aside="detailed ? 'not used' : ''" :open="!detailed">
    <div class="props">
      <Field v-for="[k, v] in costs" :key="k" :draft-key="key" :field="f('resource_costs', k)" :label="paramLabel(k).label" :value="v" :unit="paramLabel(k).unit" />
      <p class="note">
        {{
          detailed
            ? "Detailed planning takes energy from the battery model instead, so a fixed energy cost isn't applied."
            : "Geometric planning subtracts these from the spacecraft's budgets for each service."
        }}
      </p>
    </div>
  </Section>
</template>
