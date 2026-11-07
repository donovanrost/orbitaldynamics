<script setup lang="ts">
import { computed, nextTick, onMounted, ref, watch } from "vue"
import Section from "../Section.vue"
import MissionRequestEditor from "./MissionRequestEditor.vue"
import MissionItemActions from "./MissionItemActions.vue"
import { store, select, openStudy } from "../../store"
import { findItem } from "../../mission"
import { assetToken, nearestMiss, requestState, statusLabel, statusTone } from "../../domain"
import { checkLabel, checkName, fmtCheck, fmtLat, fmtLon, fmtNum, fmtT, humanize } from "../../format"
import { C, paletteVersion } from "../../draw/canvas"
import { mapControls, setTab } from "../../commands"

const props = defineProps<{ id: string }>()
// A mission request may exist only in the document (added since the last run), only in the run
// (renamed or deleted since), or in both.
const study = computed(openStudy)
const def = computed(() => (study.value?.kind === "mission" ? findItem(study.value.document, "request", props.id) : undefined))
const inRun = computed(() => !!store.run?.requests.some((x) => x.id === props.id))
const run = computed(() => store.run!)
const r = computed(() => run.value.requests.find((x) => x.id === props.id)!)
const state = computed(() => (inRun.value ? requestState(run.value, store.stage, props.id) : { status: "pending", reasons: [], opps: null }))
const analyses = computed(() => (inRun.value ? (run.value.stages[store.stage]?.analyses ?? []).filter((a) => a.req === props.id) : []))
const rel = (t: number) => fmtT(t - run.value.epoch_s)
// Only worth computing for requests the plan left out.
const miss = computed(() =>
  !inRun.value || ["scheduled", "completed"].includes(state.value.status) ? null : nearestMiss(run.value, store.stage, props.id),
)
const goToMiss = () => {
  const m = miss.value
  if (!m || m.kind === "unknown") return
  setTab("timeline")
  store.t = m.t - run.value.epoch_s
}
const strips = ref<HTMLCanvasElement[]>([])

// Each strip shows which sampled instants passed every check, across the request window.
function drawStrips() {
  strips.value.forEach((cv, i) => {
    const a = analyses.value[i]
    if (!cv || !a) return
    const w = cv.clientWidth
    const dpr = window.devicePixelRatio || 1
    cv.width = w * dpr
    cv.height = 12 * dpr
    const g = cv.getContext("2d")!
    g.scale(dpr, dpr)
    g.fillStyle = C["--line"]
    g.fillRect(0, 0, w, 12)
    const x = (t: number) => ((t - r.value.start) / (r.value.end - r.value.start)) * w
    a.s.forEach((s, j) => {
      if (!s[1]) return
      const x0 = x(s[0])
      const x1 = j < a.s.length - 1 ? x(a.s[j + 1][0]) : w
      g.fillStyle = C["--ok"]
      g.fillRect(x0, 0, Math.max(1, x1 - x0 + 0.5), 12)
    })
    const act = state.value.act
    if (act && act.asset === a.asset) {
      g.strokeStyle = C["--sun"]
      g.lineWidth = 2
      g.strokeRect(x(act.start) + 1, 1, Math.max(2, x(act.end) - x(act.start) - 2), 10)
    }
  })
}
watch(() => [analyses.value, state.value, paletteVersion.value, store.sizes.right], () => nextTick(drawStrips))
onMounted(drawStrips)
const reveal = () => (setTab("timeline"), select({ kind: "request", id: props.id }, { reveal: true }))
</script>

<template>
  <div class="insp-head">
    <div class="kind">{{ humanize(def?.model ?? "illumination") }} request</div>
    <h2>{{ id }}</h2>
    <p v-if="def && !inRun">Not in the open run yet. Save and run the mission to see whether it can be scheduled.</p>
    <p v-else-if="study?.kind === 'mission' && !def">This request is in the open run but no longer in the mission.</p>
    <div v-if="inRun" class="actions">
      <span :class="['pill', statusTone(state.status)]">{{ statusLabel(state.status) }}</span>
      <span class="pill neutral">Value {{ fmtNum(r.value) }}</span>
      <span class="pill neutral">{{ fmtNum(r.duration) }} s</span>
    </div>
    <MissionItemActions v-if="def" :study-id="study!.id" kind="request" :id="id" />
    <div v-if="inRun" class="actions">
      <button class="btn" @click="mapControls.focus()">Focus on map</button>
      <button class="btn" @click="reveal">Show in timeline</button>
    </div>
  </div>
  <Section v-if="inRun" title="Decision" :aside="run.stages[store.stage]?.name">
    <div class="props">
      <div v-if="state.act" class="good">✓ {{ state.executed ? "Executed" : "Assigned" }} to {{ state.act.asset }}, {{ rel(state.act.start) }}–{{ rel(state.act.end) }}</div>
      <div v-for="why in state.reasons" :key="why" class="reason">↳ {{ humanize(why) }}</div>
      <p v-if="state.status === 'outside_horizon'" class="note">This stage no longer plans this request.</p>
      <template v-if="state.opps != null"><div class="k">Opportunities found</div><div class="v">{{ state.opps }}</div></template>
      <p v-if="state.status === 'unfulfilled' && !state.reasons.length" class="note">The search did not place this request at the configured resolution.</p>
    </div>
  </Section>
  <Section v-if="miss && miss.kind !== 'unknown'" title="Nearest miss" :aside="`${miss.asset} · ${rel(miss.t)}`">
    <div class="props">
      <template v-if="miss.kind === 'feasible'">
        <p class="note full">
          {{ miss.asset }} passed every check at {{ rel(miss.t) }}, so geometry and lighting allowed it. Scheduling left it out: see the
          reason above.
        </p>
      </template>
      <template v-else>
        <p class="note full">
          The closest any spacecraft came: {{ miss.asset }} at {{ rel(miss.t) }}, failing
          {{ miss.blockers.length === 1 ? "one check" : `${miss.blockers.length} checks` }}.
        </p>
        <div v-for="b in miss.blockers" :key="b.id" class="reason">✕ {{ checkName(b.id) }} · {{ fmtCheck(b) }}</div>
      </template>
      <div class="actions full"><button class="btn" @click="goToMiss">Go to {{ rel(miss.t) }}</button></div>
    </div>
  </Section>
  <MissionRequestEditor v-if="def" :study-id="study!.id" :id="id" />
  <Section v-if="inRun && !def" title="Target">
    <div class="props">
      <div class="k">Site</div><div class="v">{{ r.target }}</div>
      <div class="k">Position</div><div class="v">{{ fmtLat(r.lat) }} {{ fmtLon(r.lon) }}</div>
      <div class="k">Service window</div><div class="v">{{ rel(r.start) }}–{{ rel(r.end) }}</div>
      <div class="k">Target radius</div><div class="v">{{ fmtNum(r.radius_km, 2) }} km</div>
    </div>
  </Section>
  <Section v-if="inRun && !def" title="Constraints">
    <div class="props">
      <div class="k">Minimum elevation</div><div class="v">{{ fmtNum(r.min_el) }}°</div>
      <div class="k">Max target sun elevation</div><div class="v">{{ fmtNum(r.max_sun_el) }}°</div>
      <div class="k">Min nominal irradiance</div><div class="v">{{ fmtNum(r.min_irr, 4) }} W/m²</div>
      <div class="k">Required duration</div><div class="v">{{ fmtNum(r.duration) }} s</div>
    </div>
  </Section>
  <Section v-if="analyses.length" title="Sampled feasibility" aside="per spacecraft">
    <div class="props">
      <div v-for="(a, i) in analyses" :key="a.asset" class="pair">
        <div class="pair-top">
          <span class="swatch" :style="{ background: `var(${assetToken(run, a.asset)})` }"></span>{{ a.asset }}
          <span class="mono">{{ a.ok }} / {{ a.n }} eligible</span>
        </div>
        <canvas :ref="(el) => (strips[i] = el as HTMLCanvasElement)" class="strip" height="12" aria-hidden="true"></canvas>
        <div class="checks">
          <span v-for="(v, k) in a.failed" :key="k">{{ checkLabel(String(k)) }} <b>{{ v }}</b></span>
          <span v-if="!Object.keys(a.failed).length">No failed checks</span>
        </div>
      </div>
      <p class="note">Counts cover every sampled instant in the window, including times outside the selected service.</p>
    </div>
  </Section>
</template>
