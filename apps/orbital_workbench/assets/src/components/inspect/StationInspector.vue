<script setup lang="ts">
import { computed } from "vue"
import Section from "../Section.vue"
import Field from "../Field.vue"
import MissionItemActions from "./MissionItemActions.vue"
import { store, openStudy, select, setDraft } from "../../store"
import { fieldKey, findItem, siteUplink, stationUplink } from "../../mission"
import { assetToken } from "../../domain"
import { fmtClock, fmtLat, fmtLon, fmtNum, fmtT, shortId } from "../../format"
import type { MissionStation } from "../../types"

const props = defineProps<{ id: string }>()
const study = computed(() => openStudy()!)
const key = computed(() => `study:${study.value.id}`)
const st = computed(() => findItem(study.value.document, "station", props.id) as MissionStation)
const f = (name: string) => fieldKey("station", props.id, name)

// Coverage from the open run's contact windows with this station.
const run = computed(() => (store.run?.study_id === study.value.id && store.run.status === "completed" ? store.run : null))
const ranAt = computed(() => run.value?.stations?.find((s) => s.id === props.id))
const moved = computed(
  () => !!ranAt.value && (Math.abs(ranAt.value.latitude_deg - st.value.latitude_deg) > 1e-6 || Math.abs(ranAt.value.longitude_deg - st.value.longitude_deg) > 1e-6 || ranAt.value.minimum_elevation_deg !== st.value.minimum_elevation_deg),
)
const contacts = computed(() => (ranAt.value ? run.value!.events.filter((e) => e.type === "station_contact" && e.station === props.id && e.end != null) : []))

interface Row { asset: string; n: number; total: number; longestGap: number; first: number | null }
const rows = computed<Row[]>(() => {
  const r = run.value
  if (!r || !ranAt.value) return []
  const end = r.epoch_s + r.duration_s
  return r.assets.map((a) => {
    const mine = contacts.value.filter((c) => c.asset === a.id).sort((x, y) => x.start - y.start)
    let gap = 0
    let prev = r.epoch_s
    for (const c of mine) (gap = Math.max(gap, c.start - prev)), (prev = Math.max(prev, c.end!))
    gap = Math.max(gap, end - prev)
    return { asset: a.id, n: mine.length, total: mine.reduce((s, c) => s + (c.end! - c.start), 0), longestGap: gap, first: mine[0]?.start ?? null }
  })
})
/** Share of the horizon when at least one spacecraft is in contact. */
const anyCoverage = computed(() => {
  const r = run.value
  if (!r || !contacts.value.length) return 0
  const spans = contacts.value.map((c) => [c.start, c.end!] as const).sort((a, b) => a[0] - b[0])
  let covered = 0
  let [s, e] = spans[0]
  for (const [a, b] of spans.slice(1)) {
    if (a > e) (covered += e - s), ([s, e] = [a, b])
    else e = Math.max(e, b)
  }
  return (covered + e - s) / r.duration_s
})
// Where the station came from, and whether it can transmit commands.
const site = computed(() => (st.value.site_id ? store.groundSites.find((x) => x.id === st.value.site_id) : undefined))
const uplinkDraft = computed(() => store.drafts[key.value]?.[f("uplink")])
// As planning will treat it, unsaved tick included.
const uplinkStatus = computed(() => stationUplink({ uplink: uplinkDraft.value != null ? uplinkDraft.value === "true" : st.value.uplink }))
const canUplink = computed(() => (uplinkDraft.value != null ? uplinkDraft.value === "true" : st.value.uplink !== false))
const setUplink = (on: boolean) => setDraft(key.value, f("uplink"), String(on), String(st.value.uplink !== false))
const bandLabel = (b: { band: string; uplink: boolean | null; downlink: boolean | null }) =>
  `${b.band}: ${[b.uplink && "uplink", b.downlink && "downlink"].filter(Boolean).join(", ") || "direction not documented"}`
const host = (u: string) => {
  try {
    return new URL(u).hostname.replace(/^www\./, "")
  } catch {
    return u
  }
}
const dur = (s: number) => (s >= 3600 ? fmtClock(s) : `${fmtNum(s / 60, 1)} min`)
</script>

<template>
  <div class="insp-head">
    <div class="kind">Ground station</div>
    <h2>{{ st.name }}</h2>
    <p>At {{ fmtLat(st.latitude_deg) }} {{ fmtLon(st.longitude_deg) }}. A spacecraft is in contact while it is above {{ st.minimum_elevation_deg }}° elevation here.</p>
    <div class="actions"><span :class="['pill', uplinkStatus.tone]">{{ uplinkStatus.label }}</span></div>
    <MissionItemActions :study-id="study.id" kind="station" :id="id" />
  </div>
  <p v-if="run && ranAt && moved" class="stale">Run {{ shortId(run.id) }} used this station at {{ fmtLat(ranAt.latitude_deg) }} {{ fmtLon(ranAt.longitude_deg) }}, {{ ranAt.minimum_elevation_deg }}° mask. Run again for contacts from the new settings.</p>
  <p v-else-if="run && !ranAt" class="stale">Added since run {{ shortId(run.id) }}. Run the mission to find its contacts.</p>

  <Section title="Station">
    <div class="props">
      <Field :draft-key="key" :field="f('id')" label="Name" :value="st.id" type="text" />
      <Field :draft-key="key" :field="f('latitude_deg')" label="Latitude" :value="st.latitude_deg" unit="°" />
      <Field :draft-key="key" :field="f('longitude_deg')" label="Longitude" :value="st.longitude_deg" unit="°" />
      <Field :draft-key="key" :field="f('altitude_km')" label="Altitude" :value="st.altitude_km" unit="km" />
      <Field :draft-key="key" :field="f('minimum_elevation_deg')" label="Minimum elevation" :value="st.minimum_elevation_deg" unit="°" />
      <label :class="['check', 'full', { changed: uplinkDraft != null }]">
        <input type="checkbox" :checked="canUplink" @change="setUplink(($event.target as HTMLInputElement).checked)" /> Can uplink commands
      </label>
      <p class="note">
        Contacts are geometric: the spacecraft is above the elevation mask. Link budget, antenna slewing and station availability aren't modelled yet.
        {{ canUplink ? "" : "This station counts for coverage but never carries commands." }}
      </p>
    </div>
  </Section>

  <Section v-if="st.site_id" title="From the catalog" :aside="site?.provider ?? 'no longer listed'">
    <div v-if="site" class="props">
      <div class="k">Site</div><div class="v text">{{ site.provider }} {{ site.name }}{{ site.country ? `, ${site.country}` : "" }}</div>
      <div class="k">Position</div>
      <div class="v text">{{ site.precision === "city" ? "Nearby town only; the antennas may be a few km away" : "The antenna site" }}</div>
      <div class="k">Bands</div>
      <div class="v text">{{ site.bands.length ? site.bands.map(bandLabel).join(" · ") : "Not documented" }}</div>
      <template v-if="siteUplink(site) == null">
        <p class="note">Whether this site can uplink isn't documented, so it's assumed able. Untick "Can uplink commands" if you know otherwise.</p>
      </template>
      <p v-if="site.status" class="note">Status: {{ site.status }}.</p>
      <p v-if="site.notes" class="note">Source notes: {{ site.notes }}</p>
      <div class="k">Sources</div>
      <div class="v text sources">
        <a v-for="u in site.sources" :key="u" :href="u" target="_blank" rel="noopener">{{ host(u) }}</a>
      </div>
      <p class="note">Your copy of the position can differ; runs use the mission's values.</p>
    </div>
    <p v-else class="note pad">This station came from a catalog entry that is no longer listed. Its position and settings are unchanged.</p>
  </Section>

  <Section v-if="run && ranAt" title="Coverage in the open run" :aside="`${contacts.length} ${contacts.length === 1 ? 'contact' : 'contacts'}`">
    <div class="props">
      <div class="k">Any spacecraft in contact</div><div class="v">{{ fmtNum(anyCoverage * 100, 1) }}% of the horizon</div>
      <table class="cov full">
        <thead><tr><th>Spacecraft</th><th>Contacts</th><th>Total</th><th>Longest gap</th></tr></thead>
        <tbody>
          <tr v-for="r in rows" :key="r.asset" @click="select({ kind: 'asset', id: r.asset })">
            <td><span class="swatch" :style="{ background: `var(${assetToken(run, r.asset)})` }"></span>{{ r.asset }}</td>
            <td class="mono">{{ r.n }}</td>
            <td class="mono">{{ r.n ? dur(r.total) : "—" }}</td>
            <td class="mono" :title="r.first != null ? `First contact ${fmtT(r.first - run.epoch_s)}` : 'No contact in this run'">{{ dur(r.longestGap) }}</td>
          </tr>
        </tbody>
      </table>
      <p class="note">The longest gap includes the time before the first contact and after the last one, within the {{ fmtClock(run.duration_s) }} horizon. Contacts also show on the timeline.</p>
    </div>
  </Section>
</template>

<style scoped>
.stale {
  margin: 0 16px 10px;
  padding: 7px 9px;
  border: 1px dashed var(--line);
  border-radius: 5px;
  color: var(--fg2);
  font-size: 11.5px;
  line-height: 1.5;
}
.cov {
  border-collapse: collapse;
  font-size: 11.5px;
  margin: 4px 0;
}
.cov th {
  text-align: left;
  font-weight: 500;
  color: var(--fg3);
  padding: 3px 4px;
  border-bottom: 1px solid var(--line-soft);
}
.cov td {
  padding: 4px;
  color: var(--fg2);
}
.cov tbody tr {
  cursor: pointer;
}
.cov tbody tr:hover td {
  background: var(--hover);
}
.sources {
  display: flex;
  flex-wrap: wrap;
  gap: 4px 10px;
}
.sources a {
  color: var(--focus);
}
.pad {
  padding: 0 16px 8px;
}
.cov .swatch {
  display: inline-block;
  margin-right: 6px;
}
</style>
