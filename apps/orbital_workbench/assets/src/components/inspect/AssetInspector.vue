<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import { store, select, openStudy, editMission } from "../../store"
import { groupAssets } from "../../mission"
import { allActivities, assetToken, batteryAt, stageMeta, trackAt, visibilityAngleDeg, EARTH_RADIUS_KM } from "../../domain"
import { fmtLat, fmtLon, fmtNum, fmtT, humanize } from "../../format"
import { mapControls, setTab } from "../../commands"

const props = defineProps<{ id: string }>()
const run = computed(() => store.run!)
const a = computed(() => run.value.assets.find((x) => x.id === props.id)!)
const abs = computed(() => run.value.epoch_s + store.t)
const pos = computed(() => trackAt(run.value, props.id, abs.value))
const battery = computed(() => batteryAt(run.value, store.stage, props.id, abs.value))
const budgets = computed(() => run.value.stages[store.stage]?.budgets[props.id] ?? {})
const acts = computed(() => allActivities(run.value, store.stage).filter((x) => x.asset === props.id).sort((x, y) => x.start - y.start))
const outages = computed(() => stageMeta(run.value, store.stage).outages.filter((o) => o.asset === props.id))
const minEl = computed(() => run.value.requests[0]?.min_el ?? 10)
const vis = computed(() => visibilityAngleDeg(a.value.altitude_km, minEl.value))
const group = computed(() => openStudy()?.document?.fleet.find((g) => groupAssets(g).includes(props.id)))
const showInTimeline = () => {
  setTab("timeline")
  const first = acts.value.find((x) => !x.done) ?? acts.value[0]
  if (first) store.t = first.start - run.value.epoch_s
}
</script>

<template>
  <div class="insp-head">
    <div class="kind"><span class="swatch" :style="{ background: `var(${assetToken(run, id)})` }"></span>Spacecraft</div>
    <h2>{{ id }}</h2>
    <p>Circular sun-synchronous orbit with a flat-mirror illumination payload. Values are the run's captured inputs.</p>
    <div class="actions">
      <button class="btn" @click="mapControls.focus()">Focus on map</button>
      <button class="btn" @click="showInTimeline">Show in timeline</button>
      <button v-if="group" class="btn" @click="editMission({ kind: 'fleet', id: group.id })">Edit fleet group</button>
      <button v-if="run.spacecraft_design" class="btn" @click="select({ kind: 'design', id: run.spacecraft_design.id })">Edit design</button>
    </div>
  </div>
  <Section title="At playhead" :aside="fmtT(store.t)">
    <div class="props">
      <div class="k">Sub-satellite point</div><div class="v">{{ pos ? `${fmtLat(pos.lat)} ${fmtLon(pos.lon)}` : "—" }}</div>
      <template v-if="battery">
        <div class="k">Battery energy</div><div class="v">{{ fmtNum(battery.value, 2) }} Wh</div>
        <div class="k">Battery reserve</div><div class="v">{{ battery.reserve ?? "—" }} Wh</div>
      </template>
      <template v-for="(v, k) in budgets" :key="k">
        <div class="k">{{ humanize(String(k)) }} left</div><div class="v">{{ fmtNum(v, 2) }}</div>
      </template>
      <div class="k">{{ minEl }}° visibility radius</div>
      <div class="v">{{ fmtNum(vis, 2) }}° · {{ Math.round((vis * Math.PI) / 180 * EARTH_RADIUS_KM).toLocaleString() }} km</div>
    </div>
  </Section>
  <Section v-if="outages.length" title="Availability">
    <div class="props">
      <div v-for="o in outages" :key="o.id" class="reason">⚠ {{ humanize(o.id) }}: {{ o.scope.join(", ") }} unavailable {{ fmtT(o.start - run.epoch_s) }}–{{ fmtT(o.end - run.epoch_s) }}</div>
    </div>
  </Section>
  <Section title="Orbit">
    <div class="props">
      <div class="k">Altitude</div><div class="v">{{ a.altitude_km }} km</div>
      <div class="k">Ascending node local time</div><div class="v">{{ fmtNum(a.local_time_ascending_node_h, 2) }} h</div>
      <div class="k">Initial argument of latitude</div><div class="v">{{ fmtNum(a.initial_argument_of_latitude_deg) }}°</div>
    </div>
  </Section>
  <Section title="Bus & payload">
    <div class="props">
      <div class="k">Dry mass</div><div class="v">{{ fmtNum(a.dry_mass_kg) }} kg</div>
      <div class="k">Reflective area</div><div class="v">{{ fmtNum(a.mirror_area_m2) }} m²</div>
      <div class="k">Max mirror dimension</div><div class="v">{{ fmtNum(a.mirror_max_dimension_m) }} m</div>
      <div class="k">Reflectivity</div><div class="v">{{ fmtNum(a.reflectivity, 2) }}</div>
      <div class="k">Max tracking rate</div><div class="v">{{ fmtNum(a.max_tracking_rate_deg_s, 3) }} °/s</div>
      <div class="k">Max mirror incidence</div><div class="v">{{ fmtNum(a.max_mirror_incidence_deg) }}°</div>
      <template v-for="(v, k) in a.budgets" :key="k">
        <div class="k">{{ humanize(String(k)) }} budget</div><div class="v">{{ fmtNum(v, 2) }}</div>
      </template>
    </div>
  </Section>
  <Section title="Services this stage" :aside="acts.length">
    <div class="props">
      <div class="list">
        <div v-for="x in acts" :key="x.req + x.start" class="li" @click="select({ kind: 'request', id: x.req })">
          <span :class="['dot', x.done ? 'ok' : 'done']"></span>{{ x.req }}
          <span class="mono">{{ fmtT(x.start - run.epoch_s) }}–{{ fmtT(x.end - run.epoch_s) }}{{ x.done ? " ✓" : "" }}</span>
        </div>
        <div v-if="!acts.length" class="k">No services in this stage</div>
      </div>
    </div>
  </Section>
</template>
