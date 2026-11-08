<script setup lang="ts">
import { computed, nextTick, onMounted, ref, watch } from "vue"
import Section from "../Section.vue"
import MissionRequestEditor from "./MissionRequestEditor.vue"
import MissionItemActions from "./MissionItemActions.vue"
import { store, select, openStudy, reviewing, editMission, setTime, setTimeView } from "../../store"
import { findItem } from "../../mission"
import { assetToken, decisionLead, nearestMiss, spacecraftDecisions, requestState, statusLabel, statusTone, uplinkPasses, uplinkView } from "../../domain"
import { checkLabel, checkName, fmtCheck, fmtLat, fmtLon, fmtNum, fmtT, humanize } from "../../format"
import { C, paletteVersion } from "../../draw/canvas"
import { mapControls, setTab } from "../../commands"

const props = defineProps<{ id: string }>()
// A mission request may exist only in the document (added since the last run), only in the run
// (renamed or deleted since), or in both.
const study = computed(openStudy)
// The authored request, for editing. Review shows only what the run captured.
const authored = computed(() => (study.value?.kind === "mission" ? findItem(study.value.document, "request", props.id) : undefined))
const def = computed(() => (reviewing() ? undefined : authored.value))
const inRun = computed(() => !!store.run?.requests.some((x) => x.id === props.id))
const run = computed(() => store.run!)
const r = computed(() => run.value.requests.find((x) => x.id === props.id)!)
const state = computed(() => (inRun.value ? requestState(run.value, store.stage, props.id) : { status: "pending", reasons: [], opps: null }))
// Per spacecraft: which of the library's gates (geometry and light, availability, command) stopped it.
const gates = computed(() => (inRun.value && !state.value.act ? spacecraftDecisions(run.value, store.stage, props.id) : []))
const lead = computed(() => decisionLead(gates.value))
const GATE_MARK = { clear: "✓", blocked: "✕", unchecked: "–" }
const GATE_TITLE = { clear: "Clear", blocked: "Blocked", unchecked: "Not checked: an earlier gate blocked it" }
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
// How the request's command reaches its spacecraft, when the run planned uplinks.
const uplink = computed(() => (inRun.value ? uplinkView(run.value, props.id, state.value.act) : null))
const showAt = (abs: number) => (setTab("timeline"), (store.t = abs - run.value.epoch_s))
/** For a request left out: per spacecraft, why no pass could carry its command in time. */
const uplinkWhy = computed(() => {
  const u = uplink.value
  if (!u || state.value.act) return []
  const req = u.req
  // Only spacecraft that could have served it otherwise; the rest are explained by their checks.
  return analyses.value
    .filter((a) => a.cmd && a.ok > 0)
    .map((a) => {
      const all = (run.value.commanding?.passes ?? []).filter((p) => p.asset === a.asset)
      const given = all.filter((p) => p.status === "allocated")
      const long = given.filter((p) => p.end - p.start >= req.minimum_contact_s)
      const inTime = long.filter((p) => p.end <= req.deadline_s)
      const lost = all.filter((p) => p.status !== "allocated" && p.end <= req.deadline_s).length
      const lostNote = lost ? ` ${lost} ${lost === 1 ? "pass" : "passes"} went to other spacecraft or an unavailable station.` : ""
      let text: string
      if (a.cmd!.reason === "eligible_declared_contact")
        text = `The command could be on board by ${a.cmd!.ready_at_s == null ? "?" : rel(a.cmd!.ready_at_s)}, but there is no service opportunity after that.`
      else if (!all.length) text = "No ground station sees it during the horizon."
      else if (!long.length) text = `No pass lasts the ${fmtNum(req.minimum_contact_s)} s minimum.${lostNote}`
      else if (!inTime.length)
        text = `No long-enough pass ends by ${rel(req.deadline_s)}, the window close less the service and lead time. The first ends at ${rel(long[0].end)}.${lostNote}`
      else if (!uplinkPasses(run.value, req, a.asset).length)
        text = `Booked at ${rel(req.booked_at_s!)}, after the last pass that could carry it started (${rel(inTime[inTime.length - 1].start)}).${lostNote}`
      else text = `A pass could carry the command, but there is no service opportunity after it.${lostNote}`
      return { asset: a.asset, text }
    })
})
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
/**
 * Follows the decision into time: zooms the timeline to a span and puts the playhead at its start.
 * The run, stage, selection and the panes beside it stay as they are.
 */
function showSpan(absStart: number, absEnd: number) {
  const e = run.value.epoch_s
  const pad = Math.max(30, (absEnd - absStart) * 0.5)
  setTab("timeline")
  setTimeView(absStart - e - pad, absEnd - e + pad)
  setTime(absStart - e)
}
const reveal = () => (setTab("timeline"), select({ kind: "request", id: props.id }, { reveal: true }))
</script>

<template>
  <div class="insp-head">
    <div class="kind">{{ humanize(def?.model ?? "illumination") }} request</div>
    <h2>{{ id }}</h2>
    <p v-if="def && !inRun">Not in the open run yet. Save and run the mission to see whether it can be scheduled.</p>
    <p v-else-if="study?.kind === 'mission' && !authored">This request is in the open run but no longer in the mission.</p>
    <div v-if="inRun" class="actions">
      <span :class="['pill', statusTone(state.status)]">{{ statusLabel(state.status) }}</span>
      <span class="pill neutral">Value {{ fmtNum(r.value) }}</span>
      <span class="pill neutral">{{ fmtNum(r.duration) }} s</span>
    </div>
    <MissionItemActions v-if="def" :study-id="study!.id" kind="request" :id="id" />
    <div v-if="inRun" class="actions">
      <button class="btn" @click="mapControls.focus()">Focus on map</button>
      <button class="btn" @click="reveal">Show in timeline</button>
      <button v-if="authored && !def" class="btn" @click="editMission({ kind: 'request', id })">Edit in mission</button>
    </div>
  </div>
  <Section v-if="inRun" title="Decision" :aside="run.stages[store.stage]?.name">
    <div class="props">
      <div v-if="state.act" class="good">
        <span>✓ {{ state.executed ? "Executed" : "Assigned" }} to {{ state.act.asset }}, {{ rel(state.act.start) }}–{{ rel(state.act.end) }}</span>
        <button class="row-link link follow" @click="showSpan(state.act.start, state.act.end)">Show</button>
      </div>
      <template v-else-if="gates.length">
        <div v-if="lead" class="reason">{{ lead }}</div>
        <table class="cmp gates full">
          <thead><tr><th>Spacecraft</th><th title="Geometry and lighting checks">Geometry</th><th>Available</th><th>Command</th></tr></thead>
          <tbody>
            <tr v-for="d in gates" :key="d.asset">
              <td><span class="st"><span class="swatch" :style="{ background: `var(${assetToken(run, d.asset)})` }"></span>{{ d.asset }}</span></td>
              <td v-for="g in (['physical', 'available', 'command'] as const)" :key="g" :class="['gate', d[g]]" :title="GATE_TITLE[d[g]]">
                <span aria-hidden="true">{{ GATE_MARK[d[g]] }}</span><span class="sr">{{ GATE_TITLE[d[g]] }}</span>
              </td>
            </tr>
          </tbody>
        </table>
        <p v-for="d in gates.filter((x) => x.why)" :key="d.asset" class="note gate-why">
          <b>{{ d.asset }}</b> · {{ d.why }}
          <button v-if="d.outage" class="row-link link" @click="showSpan(d.outage.start, d.outage.end)">Show outage</button>
        </p>
        <p v-if="state.reasons.length" class="note">Planner reasons: {{ state.reasons.map(humanize).join(", ").toLowerCase() }}.</p>
      </template>
      <div v-for="why in gates.length ? [] : state.reasons" :key="why" class="reason">↳ {{ humanize(why) }}</div>
      <p v-if="state.status === 'outside_horizon'" class="note">This stage no longer plans this request.</p>
      <template v-if="state.opps != null"><div class="k">Opportunities found</div><div class="v">{{ state.opps }}</div></template>
      <p v-if="state.status === 'unfulfilled' && !state.reasons.length" class="note">The search did not place this request at the configured resolution.</p>
    </div>
  </Section>
  <Section v-if="uplink" title="Uplink" :aside="uplink.req.booked_at_s == null ? 'booked before start' : `booked ${rel(uplink.req.booked_at_s)}`">
    <div class="props">
      <template v-if="state.act && uplink.carrying">
        <div class="good">✓ {{ uplink.carrying.station }} pass to {{ uplink.carrying.asset }}, {{ rel(uplink.carrying.start) }}–{{ rel(uplink.carrying.end) }}</div>
        <p class="note full">
          The first pass after booking that could carry the command. It's on board at {{ rel(uplink.carrying.end) }}, so with the
          {{ fmtNum(uplink.req.lead_time_s) }} s lead time the service could start from {{ rel(uplink.carrying.end + uplink.req.lead_time_s) }}.
        </p>
        <template v-if="uplink.bookBy">
          <div class="k">Book by</div><div class="v">{{ rel(uplink.bookBy.start) }}</div>
          <p class="note full">
            The last pass that still makes this service starts then ({{ uplink.bookBy.station }}). A later booking would lose this slot.
          </p>
        </template>
        <div class="actions full">
          <button class="btn" @click="showAt(uplink.carrying.start)">Show pass</button>
          <button v-if="uplink.bookBy && uplink.bookBy.id !== uplink.carrying.id" class="btn" @click="showAt(uplink.bookBy.start)">Show last pass</button>
        </div>
      </template>
      <p v-else-if="state.act" class="note full">Served without a matching pass in the run's results. Rerun the mission to refresh its uplink data.</p>
      <template v-else>
        <div v-for="w in uplinkWhy" :key="w.asset" class="reason">✕ {{ w.asset }}: {{ w.text }}</div>
        <p v-if="!uplinkWhy.length" class="note full">
          No spacecraft could serve it even with the command on board, so the uplink isn't what stopped it. The command would need a pass ending by
          {{ rel(uplink.req.deadline_s) }}.
        </p>
      </template>
    </div>
  </Section>
  <Section v-if="miss && miss.kind === 'miss'" title="Nearest miss" :aside="`${miss.asset} · ${rel(miss.t)}`">
    <div class="props">
      <p class="note full">
        The closest any spacecraft came: {{ miss.asset }} at {{ rel(miss.t) }}, failing
        {{ miss.blockers.length === 1 ? "one check" : `${miss.blockers.length} checks` }}.
      </p>
      <div v-for="b in miss.blockers" :key="b.id" class="reason">✕ {{ checkName(b.id) }} · {{ fmtCheck(b) }}</div>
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
