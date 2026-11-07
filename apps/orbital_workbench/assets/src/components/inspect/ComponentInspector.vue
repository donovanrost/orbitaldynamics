<script setup lang="ts">
import { computed, ref } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import { store, hasDraft, revertDraft, select, kindOf, updateComponent, duplicateComponent, deleteComponent, showMenu, addPartToDesign, setWorkspace } from "../../store"
import { fmtNum } from "../../format"
import type { DatasheetValue, FieldSpec } from "../../types"

const props = defineProps<{ id: string }>()
const c = computed(() => store.components.find((x) => x.id === props.id)!)
const kind = computed(() => kindOf(c.value.kind)!)
const key = computed(() => `component:${props.id}`)
const editable = computed(() => c.value.origin === "team")
const used = computed(() => kind.value.fields.filter((f) => f.used))
const recorded = computed(() => kind.value.fields.filter((f) => !f.used))
const entry = (f: FieldSpec): DatasheetValue | undefined => c.value.datasheet[f.id]
const docTitle = (id?: string) => c.value.sources.find((s) => s.id === id)?.title
const unit = (f: FieldSpec) => (f.unit === "fraction" ? "" : f.unit)

// Datasheet values are drafts like any other field; Save rebuilds the datasheet from them.
async function save() {
  const d = store.drafts[key.value] ?? {}
  const datasheet: Record<string, DatasheetValue> = JSON.parse(JSON.stringify(c.value.datasheet))
  for (const f of kind.value.fields) {
    const raw = d[`ds.${f.id}`]
    if (raw === undefined) continue
    if (raw.trim() === "") delete datasheet[f.id]
    else datasheet[f.id] = { ...(datasheet[f.id] ?? {}), value: Number(raw), verified: false }
  }
  const patch = {
    name: d.name ?? c.value.name,
    manufacturer: d.manufacturer ?? c.value.manufacturer,
    part_number: d.part_number ?? c.value.part_number,
    revision: d.revision ?? c.value.revision,
    notes: d.notes ?? c.value.notes,
    datasheet,
  }
  if (await updateComponent(props.id, patch, `Saved ${patch.name}. Designs using it have been recompiled.`)) revertDraft(key.value)
}

async function toggleVerified(f: FieldSpec) {
  const e = entry(f)
  if (!e) return
  await updateComponent(props.id, { datasheet: { ...c.value.datasheet, [f.id]: { ...e, verified: !e.verified } } })
}

async function setSource(f: FieldSpec, document: string, page: string) {
  const e = entry(f)
  if (!e) return
  const source = document ? { document, page: page || null } : null
  await updateComponent(props.id, { datasheet: { ...c.value.datasheet, [f.id]: { ...e, source } } })
}

const newDoc = ref({ title: "", revision: "", url: "" })
async function addSource() {
  const t = newDoc.value.title.trim()
  if (!t) return
  const id = `doc-${Date.now().toString(36)}`
  const ok = await updateComponent(props.id, { sources: [...c.value.sources, { id, title: t, revision: newDoc.value.revision || null, url: newDoc.value.url || null }] })
  if (ok) newDoc.value = { title: "", revision: "", url: "" }
}
async function removeSource(id: string) {
  const datasheet = Object.fromEntries(
    Object.entries(c.value.datasheet).map(([k, v]) => [k, v.source?.document === id ? { ...v, source: null } : v]),
  )
  await updateComponent(props.id, { sources: c.value.sources.filter((s) => s.id !== id), datasheet })
}
const confirmDelete = ref(false)

function addToDesign(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  const designs = store.spacecraft.filter((d) => d.assembly)
  showMenu(r.left, r.bottom + 4, [
    { heading: "Add to design" },
    ...(designs.length
      ? designs.map((d) => ({ label: d.name, run: () => addPartToDesign(d.id, props.id).then((ok) => ok && ((store.designId = d.id), setWorkspace("spacecraft"))) }))
      : [{ label: "No designs are built from parts yet", disabled: true }]),
  ])
}
</script>

<template>
  <div class="insp-head">
    <div class="kind">{{ kind.group }} · {{ kind.label }}</div>
    <h2>{{ c.name }}</h2>
    <p>
      <template v-if="c.origin === 'built_in'">Built-in generic part with illustrative values, not a vendor datasheet. Duplicate it to make your own.</template>
      <template v-else>Your team's part. Edits recompile every design that uses it; past runs keep the values they captured.</template>
    </p>
    <div class="actions">
      <template v-if="editable && hasDraft(key)">
        <button class="btn primary" :disabled="store.saving" @click="save">Save part</button>
        <button class="btn" @click="revertDraft(key)">Revert</button>
      </template>
      <button v-else class="btn" @click="duplicateComponent(id)">Duplicate</button>
      <button v-if="!hasDraft(key)" class="btn" aria-haspopup="menu" @click="addToDesign">Add to design…</button>
      <template v-if="editable && !hasDraft(key)">
        <button v-if="!confirmDelete" class="btn" @click="confirmDelete = true">Delete…</button>
        <template v-else>
          <button class="btn" @click="deleteComponent(id)">Delete {{ c.name }}</button>
          <button class="btn" @click="confirmDelete = false">Keep</button>
        </template>
      </template>
    </div>
  </div>

  <Section v-if="editable" title="Identity">
    <div class="props">
      <Field :draft-key="key" field="name" label="Name" :value="c.name" type="text" />
      <Field :draft-key="key" field="manufacturer" label="Manufacturer" :value="c.manufacturer" type="text" />
      <Field :draft-key="key" field="part_number" label="Part number" :value="c.part_number" type="text" />
      <Field :draft-key="key" field="revision" label="Revision" :value="c.revision" type="text" />
    </div>
  </Section>
  <Section v-else title="Identity">
    <div class="props">
      <div class="k">Manufacturer</div><div class="v text">{{ c.manufacturer ?? "—" }}</div>
      <div class="k">Part number</div><div class="v">{{ c.part_number ?? "—" }}</div>
    </div>
  </Section>

  <Section title="Model" :aside="kind.model.library_model">
    <div class="props">
      <p class="note full">{{ kind.model.summary }}</p>
      <p class="note full"><b>Not modelled:</b> {{ kind.model.ignores }}</p>
      <template v-if="kind.model.record"><div class="k">Fidelity record</div><div class="v" :title="kind.model.record">planning grade</div></template>
    </div>
  </Section>

  <Section title="Datasheet · used by the model" :aside="`${used.filter((f) => entry(f)?.value != null).length}/${used.length}`">
    <div class="props">
      <template v-for="f in used" :key="f.id">
        <Field v-if="editable" :draft-key="key" :field="`ds.${f.id}`" :label="f.label" :value="entry(f)?.value ?? ''" :unit="unit(f)" />
        <template v-else><div class="k" :title="f.help ?? ''">{{ f.label }}</div><div class="v">{{ entry(f)?.value != null ? `${fmtNum(entry(f)!.value, 3)} ${unit(f)}` : "—" }}</div></template>
        <div v-if="entry(f)" class="ds-meta full">
          <span>{{ docTitle(entry(f)?.source?.document) ?? "no source" }}{{ entry(f)?.source?.page ? ` · p. ${entry(f)!.source!.page}` : "" }}</span>
          <button v-if="editable" :class="['ds-verify', { on: entry(f)?.verified }]" :title="entry(f)?.verified ? 'Checked against the source' : 'Mark as checked against the source'" @click="toggleVerified(f)">
            {{ entry(f)?.verified ? "✓ verified" : "unverified" }}
          </button>
          <span v-else :class="['ds-verify', { on: entry(f)?.verified }]">{{ entry(f)?.verified ? "✓ verified" : "unverified" }}</span>
          <select v-if="editable && c.sources.length" class="select ds-src" :value="entry(f)?.source?.document ?? ''" aria-label="Source document" @change="setSource(f, ($event.target as HTMLSelectElement).value, String(entry(f)?.source?.page ?? ''))">
            <option value="">No source</option>
            <option v-for="s in c.sources" :key="s.id" :value="s.id">{{ s.title }}</option>
          </select>
          <input v-if="editable && entry(f)?.source?.document" class="ds-page" placeholder="page" :value="entry(f)?.source?.page ?? ''" aria-label="Page" @change="setSource(f, entry(f)!.source!.document!, ($event.target as HTMLInputElement).value)" />
        </div>
      </template>
    </div>
  </Section>

  <Section title="Datasheet · recorded only" :aside="`${recorded.length} fields`" :open="false">
    <div class="props">
      <p class="note full">The current model ignores these. They're kept for when it grows, and for your own reference.</p>
      <template v-for="f in recorded" :key="f.id">
        <Field v-if="editable" :draft-key="key" :field="`ds.${f.id}`" :label="f.label" :value="entry(f)?.value ?? ''" :unit="unit(f)" />
        <template v-else><div class="k">{{ f.label }}</div><div class="v">{{ entry(f)?.value != null ? `${fmtNum(entry(f)!.value, 3)} ${unit(f)}` : "—" }}</div></template>
      </template>
    </div>
  </Section>

  <Section title="Sources" :aside="c.sources.length">
    <div class="props">
      <div class="list">
        <div v-for="s in c.sources" :key="s.id" class="li">
          <a v-if="s.url" :href="s.url" target="_blank" rel="noopener">{{ s.title }}</a><span v-else>{{ s.title }}</span>
          <span class="mono">{{ s.revision ? `rev ${s.revision}` : "" }}</span>
          <button v-if="editable" class="x" :aria-label="`Remove ${s.title}`" @click="removeSource(s.id)">×</button>
        </div>
        <div v-if="!c.sources.length" class="k">No source documents yet</div>
      </div>
      <template v-if="editable">
        <label class="k" for="src-title">Add a document</label>
        <span class="inp"><input id="src-title" v-model="newDoc.title" type="text" placeholder="Datasheet title" @keydown.enter="addSource" /></span>
        <label class="k" for="src-rev">Revision</label>
        <span class="inp"><input id="src-rev" v-model="newDoc.revision" type="text" placeholder="e.g. C" /></span>
        <label class="k" for="src-url">Link</label>
        <span class="inp"><input id="src-url" v-model="newDoc.url" type="text" placeholder="https://…" /></span>
        <div class="actions full"><button class="btn" :disabled="!newDoc.title.trim()" @click="addSource">Add source</button></div>
      </template>
    </div>
  </Section>

  <Section title="Used by" :aside="c.used_by.length">
    <div class="props">
      <div class="list">
        <div v-for="d in c.used_by" :key="d.id" class="li" @click="select({ kind: 'design', id: d.id })">{{ d.name }}<span class="mono">design</span></div>
        <div v-if="!c.used_by.length" class="k">Not in any design yet</div>
      </div>
    </div>
  </Section>
</template>

<style scoped>
.ds-meta {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
  margin: -1px 0 6px;
  font-size: 11px;
  color: var(--fg3);
}
.ds-verify {
  font-size: 10.5px;
  color: var(--fg3);
  border: 1px solid var(--line);
  border-radius: 10px;
  padding: 0 6px;
}
.ds-verify.on {
  color: var(--ok);
  border-color: color-mix(in srgb, var(--ok) 50%, var(--line));
}
.ds-src {
  width: auto;
  max-width: 140px;
  height: 20px;
  font-size: 11px;
}
.ds-page {
  width: 44px;
  height: 20px;
  border: 1px solid var(--line);
  border-radius: 4px;
  background: var(--bg);
  color: var(--fg);
  font: 11px var(--font-mono);
  padding: 0 4px;
}
.x {
  color: var(--fg3);
  padding: 0 4px;
}
</style>
