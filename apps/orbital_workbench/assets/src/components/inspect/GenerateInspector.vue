<script setup lang="ts">
// Generates many requests at once: at existing targets or a new grid of them, over one window
// or repeating windows. Nothing is saved until the reviewed changes are applied, which also saves
// the mission's other pending edits; the review lists those too.
import { computed, nextTick, onUnmounted, reactive, ref, watch, watchEffect } from "vue"
import Section from "../Section.vue"
import { store, openStudy, select, generateRequests } from "../../store"
import { MAX_GRID_TARGETS, MAX_REQUESTS, applyDrafts, documentChanges, generate, gridTargets, windows, type GenerateSpec } from "../../mission"
import { fmtT } from "../../format"
import { mapControls } from "../../commands"

const study = computed(() => openStudy()!)
const doc = computed(() => study.value.document!)
const first = doc.value.requests[0]

const form = reactive({
  targetMode: "existing" as "existing" | "grid",
  ids: doc.value.targets.map((t) => t.id),
  lat0: 0,
  lat1: 30,
  lon0: Math.round(doc.value.targets[0]?.longitude_deg ?? 0),
  lon1: Math.round(doc.value.targets[0]?.longitude_deg ?? 0) + 30,
  spacing: 10,
  minElevation: doc.value.targets[0]?.minimum_elevation_deg ?? 10,
  windowMode: "horizon" as "horizon" | "repeat",
  every: 1200,
  length: 1200,
  offset: 0,
  duration: first?.duration_s ?? 40,
  value: first?.value ?? 10,
  template: first?.id ?? "",
  replace: false,
  /** Text so blank can mean "booked before the mission starts". */
  bookedBefore: "",
})
const commanding = computed(() => !!doc.value.commanding)

const spec = computed<GenerateSpec>(() => ({
  targets:
    form.targetMode === "grid"
      ? { mode: "grid", lat: [form.lat0, form.lat1], lon: [form.lon0, form.lon1], spacing: form.spacing, minElevation: form.minElevation }
      : { mode: "existing", ids: form.ids },
  windows: form.windowMode === "repeat" ? { mode: "repeat", every: form.every, length: form.length, offset: form.offset } : { mode: "horizon" },
  duration: form.duration,
  value: form.value,
  template: form.template,
  replace: form.replace,
  bookedBefore: commanding.value && String(form.bookedBefore).trim() !== "" ? Number(form.bookedBefore) : null,
}))

const grid = computed(() => gridTargets(spec.value).length)
const spans = computed(() => windows(doc.value, spec.value))
const targetCount = computed(() => (form.targetMode === "grid" ? grid.value : form.ids.length))
const adds = computed(() => (grid.value <= MAX_GRID_TARGETS ? targetCount.value * spans.value.length : 0))
const total = computed(() => adds.value + (form.replace ? 0 : doc.value.requests.length))
const problem = computed(() => {
  if (form.targetMode === "grid" && grid.value > MAX_GRID_TARGETS) return `That grid has ${grid.value} points; use at most ${MAX_GRID_TARGETS}. Widen the spacing or shrink the area.`
  if (!targetCount.value) return "Choose at least one target."
  if (!(form.duration > 0)) return "The service needs a duration."
  if (!spans.value.length) return "No window fits the service inside the horizon."
  if (spec.value.bookedBefore != null && !Number.isFinite(spec.value.bookedBefore)) return "The booking time needs a number of seconds, or blank."
  if (total.value > MAX_REQUESTS) return `The mission would have ${total.value} requests; the limit is ${MAX_REQUESTS}.`
  return null
})
const sample = computed(() => (problem.value ? [] : generate(doc.value, spec.value).requests.slice(0, 3).map((r) => r.id)))

// The mission as it will be saved: pending edits applied first, exactly as Apply does.
const drafted = computed<{ doc: typeof doc.value | null; error: string | null }>(() => {
  try {
    return { doc: applyDrafts(doc.value, store.drafts[`study:${study.value.id}`]).doc, error: null }
  } catch (e) {
    return { doc: null, error: e instanceof Error ? e.message : String(e) }
  }
})
const otherEdits = computed(() => (drafted.value.doc ? documentChanges(doc.value, drafted.value.doc) : []))
const outcome = computed(() => {
  const d = drafted.value.doc
  if (!d || problem.value) return null
  const out = generate(d, spec.value)
  return { targets: out.targets.length, requests: out.requests.length, replaced: form.replace ? d.requests.length : 0, total: out.requests.length + (form.replace ? 0 : d.requests.length) }
})

// Review, then apply. Changing anything after reviewing goes back to the form.
const reviewing = ref(false)
const reviewEl = ref<HTMLElement>()
watch(spec, () => (reviewing.value = false), { deep: true })
async function review() {
  reviewing.value = true
  await nextTick()
  reviewEl.value?.scrollIntoView({ block: "nearest", behavior: "smooth" })
}
const apply = () => generateRequests(study.value.id, spec.value).then((ok) => ok && mapControls.fit())

// The proposed grid on the map, in an unsaved style, while this form is open.
watchEffect(() => {
  if (form.targetMode !== "grid") return (store.gridPreview = null)
  const lats = [Math.min(form.lat0, form.lat1), Math.max(form.lat0, form.lat1)]
  const lons = [Math.min(form.lon0, form.lon1), Math.max(form.lon0, form.lon1)]
  const pts = gridTargets(spec.value)
  store.gridPreview = { box: [lats[0], lats[1], lons[0], lons[1]], points: pts.length <= 1000 ? pts : [] }
})
onUnmounted(() => (store.gridPreview = null))
const rel = (abs: number) => fmtT(abs - doc.value.epoch_s)
const toggle = (id: string, on: boolean) => (form.ids = on ? [...form.ids, id] : form.ids.filter((x) => x !== id))
</script>

<template>
  <div class="insp-head">
    <div class="kind">Generate requests</div>
    <h2>{{ study.name }}</h2>
    <p>Creates requests in bulk with the same service, at existing targets or a new grid of targets. Set it up below, then review the changes before applying them.</p>
    <p :class="problem ? 'gen-problem' : 'gen-summary'">
      <template v-if="problem">{{ problem }}</template>
      <template v-else>
        {{ targetCount }} {{ targetCount === 1 ? "target" : "targets" }}{{ form.targetMode === "grid" ? " (new)" : "" }} × {{ spans.length }}
        {{ spans.length === 1 ? "window" : "windows" }} = {{ adds }} requests. The mission will have {{ total }} of {{ MAX_REQUESTS }}. Named like {{ sample.join(", ") }}{{ adds > 3 ? "…" : "" }}
      </template>
    </p>
  </div>

  <Section title="Where">
    <div class="props">
      <div class="choice" role="radiogroup" aria-label="Targets">
        <label :class="{ on: form.targetMode === 'existing' }">
          <input v-model="form.targetMode" type="radio" value="existing" />
          <b>At existing targets</b>
          <small>One set of requests at each target ticked below.</small>
        </label>
        <label :class="{ on: form.targetMode === 'grid' }">
          <input v-model="form.targetMode" type="radio" value="grid" />
          <b>At a new grid of targets</b>
          <small>Adds a target at every grid point in a latitude and longitude box.</small>
        </label>
      </div>
      <div v-if="form.targetMode === 'existing'" class="list">
        <label v-for="t in doc.targets" :key="t.id" class="li check">
          <input type="checkbox" :checked="form.ids.includes(t.id)" @change="toggle(t.id, ($event.target as HTMLInputElement).checked)" />{{ t.name }}
          <span class="mono">{{ t.latitude_deg.toFixed(1) }}°, {{ t.longitude_deg.toFixed(1) }}°</span>
        </label>
      </div>
      <template v-else>
        <label class="k" for="g-lat0">Latitude from</label><span class="inp"><input id="g-lat0" v-model.number="form.lat0" type="number" step="any" /><em>°</em></span>
        <label class="k" for="g-lat1">Latitude to</label><span class="inp"><input id="g-lat1" v-model.number="form.lat1" type="number" step="any" /><em>°</em></span>
        <label class="k" for="g-lon0">Longitude from</label><span class="inp"><input id="g-lon0" v-model.number="form.lon0" type="number" step="any" /><em>°</em></span>
        <label class="k" for="g-lon1">Longitude to</label><span class="inp"><input id="g-lon1" v-model.number="form.lon1" type="number" step="any" /><em>°</em></span>
        <label class="k" for="g-spacing">Spacing</label><span class="inp"><input id="g-spacing" v-model.number="form.spacing" type="number" step="any" min="0.01" /><em>°</em></span>
        <label class="k" for="g-minel">Minimum elevation</label><span class="inp"><input id="g-minel" v-model.number="form.minElevation" type="number" step="any" /><em>°</em></span>
        <p class="note">{{ grid }} grid {{ grid === 1 ? "point" : "points" }}, drawn on the map as dashed, unsaved targets. North and east are positive.</p>
        <div class="actions full"><button class="btn" @click="store.gridPreview && mapControls.frame(store.gridPreview.box)">Show on map</button></div>
      </template>
    </div>
  </Section>

  <Section title="When">
    <div class="props">
      <div class="choice" role="radiogroup" aria-label="Windows">
        <label :class="{ on: form.windowMode === 'horizon' }">
          <input v-model="form.windowMode" type="radio" value="horizon" />
          <b>One window over the horizon</b>
          <small>Each target is served once, any time from {{ rel(doc.epoch_s) }} to {{ rel(doc.epoch_s + doc.duration_s) }}.</small>
        </label>
        <label :class="{ on: form.windowMode === 'repeat' }">
          <input v-model="form.windowMode" type="radio" value="repeat" />
          <b>Repeating windows</b>
          <small>A new request at each target every interval, each open for the window length.</small>
        </label>
      </div>
      <template v-if="form.windowMode === 'repeat'">
        <label class="k" for="g-every">Every</label><span class="inp"><input id="g-every" v-model.number="form.every" type="number" step="any" /><em>s</em></span>
        <label class="k" for="g-length">Window length</label><span class="inp"><input id="g-length" v-model.number="form.length" type="number" step="any" /><em>s</em></span>
        <label class="k" for="g-offset">First opens at</label><span class="inp"><input id="g-offset" v-model.number="form.offset" type="number" step="any" /><em>s</em></span>
        <p class="note">{{ spans.length }} {{ spans.length === 1 ? "window" : "windows" }}{{ spans.length ? `, the first ${rel(spans[0][0])}–${rel(spans[0][1])}` : "" }}. A window that would end past the horizon is shortened, and dropped if the service no longer fits.</p>
      </template>
    </div>
  </Section>

  <Section title="Service">
    <div class="props">
      <label class="k" for="g-duration">Service duration</label><span class="inp"><input id="g-duration" v-model.number="form.duration" type="number" step="any" /><em>s</em></span>
      <label class="k" for="g-value">Value</label><span class="inp"><input id="g-value" v-model.number="form.value" type="number" step="any" /></span>
      <label class="k" for="g-template">Copy parameters from</label>
      <select id="g-template" v-model="form.template" class="select">
        <option v-for="r in doc.requests" :key="r.id" :value="r.id">{{ r.id }}</option>
      </select>
      <p class="note">The new requests copy that request's model, its parameters and fixed costs.</p>
      <template v-if="commanding">
        <label class="k" for="g-booked">Booked before window</label><span class="inp"><input id="g-booked" v-model="form.bookedBefore" type="number" step="any" placeholder="before start" /><em>s</em></span>
        <p class="note">Each request is booked this long before its window opens, so only passes after that can carry its command. Blank means booked before the mission starts.</p>
      </template>
    </div>
  </Section>

  <Section title="Existing requests">
    <div class="props">
      <div class="choice full" role="radiogroup" aria-label="Existing requests">
        <label :class="{ on: !form.replace }">
          <input v-model="form.replace" type="radio" :value="false" />
          <b>Keep the current {{ doc.requests.length }}</b>
          <small>The new requests are added alongside them.</small>
        </label>
        <label :class="{ on: form.replace }">
          <input v-model="form.replace" type="radio" :value="true" />
          <b>Replace all {{ doc.requests.length }}</b>
          <small>Every current request is removed. Targets stay.</small>
        </label>
      </div>
    </div>
  </Section>

  <div ref="reviewEl" class="gen-review">
    <template v-if="!reviewing">
      <div class="actions">
        <button class="btn primary" :disabled="!!problem || !outcome" @click="review">Review changes</button>
        <button class="btn" @click="select({ kind: 'study', id: study.id })">Cancel</button>
      </div>
      <p v-if="problem" class="gen-problem">{{ problem }}</p>
      <p v-else-if="drafted.error" class="gen-problem">A pending edit can't be saved yet: {{ drafted.error }} Fix it before generating.</p>
    </template>
    <template v-else-if="outcome">
      <h3>Applying will save these changes</h3>
      <ul>
        <li v-if="outcome.targets"><b>Add {{ outcome.targets }} {{ outcome.targets === 1 ? "target" : "targets" }}</b> on the grid shown dashed on the map</li>
        <li><b>Add {{ outcome.requests }} {{ outcome.requests === 1 ? "request" : "requests" }}</b>, named like {{ sample.join(", ") }}{{ outcome.requests > 3 ? "…" : "" }}</li>
        <li v-if="outcome.replaced" class="warn"><b>Remove all {{ outcome.replaced }} current {{ outcome.replaced === 1 ? "request" : "requests" }}</b></li>
        <li>The mission will have {{ outcome.total }} of {{ MAX_REQUESTS }} requests</li>
        <li v-if="otherEdits.length" class="warn"><b>Also save your other pending edits:</b> {{ otherEdits.join(" · ") }}</li>
        <li v-else class="quiet">No other pending edits are saved with it</li>
      </ul>
      <div class="actions">
        <button class="btn primary" :disabled="store.saving" @click="apply">Apply</button>
        <button class="btn" @click="reviewing = false">Back</button>
      </div>
    </template>
  </div>
</template>

<style scoped>
.gen-review {
  padding: 12px 16px 16px;
  border-top: 1px solid var(--line-soft);
}
.gen-review h3 {
  margin: 0 0 6px;
  font-size: 12.5px;
}
.gen-review ul {
  margin: 0 0 10px;
  padding-left: 18px;
  font-size: 12px;
  line-height: 1.6;
  color: var(--fg2);
}
.gen-review li.warn {
  color: var(--warn);
}
.gen-review li.quiet {
  color: var(--fg3);
}
.gen-summary,
.gen-problem {
  font-size: 11.5px;
  line-height: 1.5;
  margin: 8px 0 0;
}
.gen-summary {
  color: var(--fg2);
}
.gen-problem {
  color: var(--warn);
}
.li.check {
  cursor: pointer;
}
.li.check input {
  margin: 0;
}
</style>
