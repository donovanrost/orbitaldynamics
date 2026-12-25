<script setup lang="ts">
import { computed, onMounted, ref } from "vue"
import AddToDesign from "../AddToDesign.vue"
import Section from "../Section.vue"
import FactEditor from "./FactEditor.vue"
import RecordView from "./RecordView.vue"
import { api, ApiError } from "../../api"
import { blankRecord, draftFor, fieldIssues, payload, pretty, type Detail, type Issue, type Options, type Selections } from "../../records"
import { store, kindOf, refreshCatalog, select, duplicateComponent, deleteComponent } from "../../store"

const props = defineProps<{ id: string }>()
const creating = props.id === "new"
const detail = ref<Detail>()
const editing = ref(creating)
const draft = ref(draftFor(blankRecord(store.catalog.kind)))
const schema = computed(() => kindOf(draft.value.record.kind))
const issues = ref<Issue[]>([])
const error = ref("")
const saving = ref(false)
const adding = ref(false)
const confirmDelete = ref(false)
const options = ref<Options>()
const choices = ref<Selections>({})
const factId = ref("")
const field = ref("")
const dirty = ref(creating)

function report(e: unknown) {
  error.value = e instanceof Error ? e.message : String(e)
  issues.value = e instanceof ApiError ? e.issues : []
}
onMounted(async () => {
  if (creating) return
  try { detail.value = await api.component(props.id) } catch (e) { report(e) }
})
function edit(d: Detail) {
  draft.value = draftFor(d.record)
  choices.value = JSON.parse(pretty(d.selections))
  options.value = d
  editing.value = true
  dirty.value = false
}
function addFact() {
  error.value = ""
  const spec = schema.value?.fields.find(f => f.id === field.value)
  const id = factId.value.trim() || spec?.id
  if (!id || id in draft.value.facts) { error.value = "Enter a unique fact id."; return }
  draft.value.facts[id] = pretty({ type: "quantity", property: spec?.property ?? id, unit: spec?.unit ?? "1", value: null, source: { transcription: "assumed", basis: "" } })
  factId.value = ""
  dirty.value = true
}
async function check() {
  error.value = ""
  issues.value = []
  try {
    const record = payload(draft.value).record
    const result = await api.options(record)
    if (pretty(record) !== pretty(payload(draft.value).record)) return
    options.value = result
    const next = JSON.parse(pretty(result.selections)) as Selections
    for (const option of result.options) {
      const { variant, id } = option.model
      const previous = choices.value[variant]
      if (!previous || option.status === "unavailable") continue
      for (const sibling of result.options) if (sibling.model.id === id) delete next[sibling.model.variant]
      next[variant] = {}
      for (const [name, choice] of Object.entries(previous)) {
        const valid = option.candidates[name]?.find(c => c.fact === choice.fact && c.statistic === choice.statistic && c.unit === choice.unit)
        if (valid) next[variant][name] = valid
      }
    }
    choices.value = next
    dirty.value = false
  } catch (e) { report(e) }
}
function enable(variant: string, model: string, enabled: boolean) {
  for (const o of options.value?.options ?? []) if (o.model.id === model) delete choices.value[o.model.variant]
  if (enabled) choices.value[variant] = { ...options.value?.selections[variant] }
}
function choose(variant: string, name: string, raw: string) {
  if (raw) choices.value[variant][name] = JSON.parse(raw)
  else delete choices.value[variant][name]
}
async function save() {
  if (dirty.value || saving.value) return
  saving.value = true
  error.value = ""
  issues.value = []
  try {
    const data = payload(draft.value, choices.value)
    const saved = creating ? await api.createComponent(data) : await api.updateComponent(props.id, data)
    await refreshCatalog()
    detail.value = saved
    editing.value = false
    select({ kind: "component", id: saved.id })
  } catch (e) { report(e) } finally { saving.value = false }
}
</script>

<template>
  <div class="insp-head">
    <div class="kind">{{ detail?.origin === 'built_in' ? 'Generic · read only' : 'Team catalog' }}</div>
    <h2>{{ detail?.name ?? (creating ? 'New component' : 'Loading record…') }}</h2>
    <div v-if="detail && !editing" class="actions">
      <button v-if="detail.origin === 'team'" class="btn primary" @click="edit(detail)">Edit revision</button>
      <button class="btn" @click="duplicateComponent(id)">Duplicate</button>
      <button class="btn" @click="adding = true">Add to design…</button>
      <button v-if="detail.origin === 'team'" class="btn" @click="confirmDelete ? deleteComponent(id) : confirmDelete = true">{{ confirmDelete ? "Confirm deletion" : "Delete…" }}</button>
    </div>
    <p v-if="error" role="alert">{{ error }}</p>
    <p v-for="i in issues" :key="i.path" role="alert">{{ i.path }} · {{ i.message }}</p>
  </div>
  <RecordView v-if="detail && !editing" :detail="detail" :issues="issues" />
  <form v-if="editing" @submit.prevent="save">
    <Section title="Identity">
      <div class="editor">
        <label>Kind<input v-model="draft.record.kind" :disabled="!creating" @input="dirty = true" /></label>
        <p v-if="!schema?.supported">Record only. This kind has no planner model.</p>
        <label>Name<input v-model="draft.record.part.name" /></label>
        <label>Manufacturer<input v-model="draft.record.part.manufacturer" required /></label>
        <label>Part number<input v-model="draft.record.part.part_number" required /></label>
        <label>Notes<textarea v-model="draft.record.notes" rows="2" /></label>
      </div>
    </Section>
    <Section title="Facts">
      <div class="editor">
        <p>Give each value a source. Open its JSON to add a locator, measurement conditions, tolerance or curve points.</p>
        <div v-for="(_,id) in draft.facts" :key="id">
          <FactEditor :id="id" :text="draft.facts[id]" @change="draft.facts[id] = $event; dirty = true" />
          <p v-for="i in fieldIssues(issues,'facts.' + id)" :key="i.path" role="alert">{{ i.message }}</p>
          <button type="button" class="btn" @click="delete draft.facts[id]; dirty = true">Remove fact</button>
        </div>
        <select v-model="field" aria-label="Parameter template">
          <option value="">Custom fact</option>
          <option v-for="f in schema?.fields" :key="f.id" :value="f.id">{{ f.label }} ({{ f.unit }})</option>
        </select>
        <input v-model="factId" aria-label="Fact id" :placeholder="field || 'Unique fact id'" />
        <button class="btn" type="button" @click="addFact">Add fact</button>
        <label>Documents (JSON)<textarea v-model="draft.documents" rows="5" @input="dirty = true" /></label>
        <label>Curation (JSON)<textarea v-model="draft.curation" rows="4" @input="dirty = true" /></label>
      </div>
    </Section>
    <Section title="Model selections">
      <div class="editor">
        <button v-if="dirty" type="button" class="btn" @click="check">Check facts and suggest selections</button>
        <template v-else>
          <div v-for="o in options?.options" :key="o.model.variant">
            <label><input type="checkbox" :disabled="o.status === 'unavailable'" :checked="!!choices[o.model.variant]" @change="enable(o.model.variant,o.model.id,($event.target as HTMLInputElement).checked)" /> {{ o.model.variant }}</label>
            <p v-if="o.status === 'unavailable'">Requires {{ o.missing.join(", ") || "equipment power facts" }}</p>
            <template v-if="choices[o.model.variant]">
              <label v-for="(list,k) in o.candidates" :key="k">{{ k }} {{ o.binding_parameters[k].required ? '*' : '' }}
                <select :value="JSON.stringify(choices[o.model.variant][k]) || ''" @change="choose(o.model.variant,k,($event.target as HTMLSelectElement).value)">
                  <option value="">No selection</option>
                  <option v-for="item in list" :key="pretty(item)" :value="JSON.stringify(item)">{{ item.fact }} · {{ item.statistic }} ({{ item.unit }})</option>
                </select>
              </label>
            </template>
          </div>
        </template>
        <p v-if="error" role="alert">{{ error }}</p>
        <button class="btn primary" :disabled="dirty || saving">{{ saving ? 'Saving…' : 'Save revision' }}</button>
        <button type="button" class="btn" @click="creating ? store.catalog.part = null : editing = false">Cancel</button>
      </div>
    </Section>
  </form>
  <AddToDesign v-if="adding" :component-id="id" @close="adding = false" />
</template>

<style scoped>
.editor { display: grid; gap: 10px; padding: 12px; overflow-wrap: anywhere; min-width: 0 }
.editor > * { min-width: 0 }
input:not([type=checkbox]), textarea, select { display: block; width: 100%; margin-top: 4px; border: 1px solid var(--line); border-radius: 4px; padding: 6px; background: var(--bg); color: var(--fg) }
textarea { resize: vertical; font: 11px/1.5 var(--font-mono) }
[role=alert] { color: var(--bad); overflow-wrap: anywhere }
</style>
