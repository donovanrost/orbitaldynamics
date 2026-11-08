<script setup lang="ts">
// Chooses ground stations from the catalog of known commercial sites. Ticked sites also light up
// on the map, where clicking one ticks it too. Nothing is saved until Add.
import { computed, onUnmounted, reactive, ref, watchEffect } from "vue";
import Section from "../Section.vue";
import {
  store,
  openStudy,
  select,
  addCatalogStations,
  addMissionItem,
} from "../../store";
import { siteUplink } from "../../mission";
import { fmtLat, fmtLon } from "../../format";
import type { GroundSite } from "../../types";

const study = computed(() => openStudy()!);
const doc = computed(() => study.value.document!);
const query = ref("");
const provider = ref("");
// Three kinds of site, filtered separately: planning treats "unknown" as able to uplink, which
// matters when the mission needs command delivery.
type UplinkKind = "documented" | "unknown" | "receive";
const kindOf = (s: GroundSite): UplinkKind => {
  const u = siteUplink(s);
  return u === true ? "documented" : u === false ? "receive" : "unknown";
};
const showKinds = reactive<Record<UplinkKind, boolean>>({
  documented: true,
  unknown: true,
  receive: !doc.value.commanding,
});
const UPLINK_FILTERS: { id: UplinkKind; label: string }[] = [
  { id: "documented", label: "Documented uplink" },
  { id: "unknown", label: "Uplink unknown" },
  { id: "receive", label: "Receive only" },
];
const kindCount = (k: UplinkKind) => store.groundSites.filter((s) => kindOf(s) === k).length;

const inMission = computed(
  () =>
    new Set((doc.value.stations ?? []).map((s) => s.site_id).filter(Boolean)),
);
const providers = computed(() =>
  [...new Set(store.groundSites.map((s) => s.provider))].sort(),
);
const shown = computed(() => {
  const q = query.value.trim().toLowerCase();
  return store.groundSites.filter(
    (s) =>
      (!provider.value || s.provider === provider.value) &&
      showKinds[kindOf(s)] &&
      (!q ||
        `${s.name} ${s.provider} ${s.country ?? ""}`.toLowerCase().includes(q)),
  );
});
const groups = computed(() => {
  const by = new Map<string, GroundSite[]>();
  for (const s of shown.value)
    by.set(s.provider, [...(by.get(s.provider) ?? []), s]);
  return [...by.entries()];
});
// The map shows what the list shows (plus anything ticked).
watchEffect(() => (store.stationShown = shown.value.map((s) => s.id)));
const picked = computed(() =>
  store.stationPick.filter((id) => !inMission.value.has(id)),
);
const toggle = (id: string, on: boolean) =>
  (store.stationPick = on
    ? [...new Set([...store.stationPick, id])]
    : store.stationPick.filter((x) => x !== id));
const pickAll = (sites: GroundSite[]) =>
  (store.stationPick = [
    ...new Set([
      ...store.stationPick,
      ...sites.filter((s) => !inMission.value.has(s.id)).map((s) => s.id),
    ]),
  ]);

const bandLabel = (b: GroundSite["bands"][number]) =>
  `${b.band}${b.uplink ? "↑" : ""}${b.downlink ? "↓" : ""}${b.uplink == null && b.downlink == null ? "?" : ""}`;
const uplinkNote = (s: GroundSite) => {
  const u = siteUplink(s);
  return u === true
    ? "documented uplink"
    : u === false
      ? "receive only"
      : doc.value.commanding
        ? "uplink unknown · planning assumes it can"
        : "uplink unknown";
};
const cancel = () => (
  (store.stationPick = []),
  select({ kind: "study", id: study.value.id })
);
onUnmounted(() => {
  store.stationShown = [];
  if (store.sel.kind !== "pick-stations") store.stationPick = [];
});
</script>

<template>
  <div class="insp-head">
    <div class="kind">Ground stations</div>
    <h2>Choose from the catalog</h2>
    <p>
      Known commercial antenna sites. Tick the ones this mission can use; they
      also light up on the map, where clicking a site ticks it.
    </p>
    <div class="actions">
      <button
        class="btn primary"
        :disabled="!picked.length || store.saving"
        @click="addCatalogStations(study.id, picked)"
      >
        {{
          picked.length
            ? `Add ${picked.length} ${picked.length === 1 ? "station" : "stations"}`
            : "Add stations"
        }}
      </button>
      <button class="btn" @click="cancel">Cancel</button>
    </div>
  </div>

  <Section title="Filter">
    <div class="props">
      <label class="k" for="pick-q">Search</label>
      <span class="inp"
        ><input
          id="pick-q"
          v-model="query"
          type="text"
          placeholder="name, provider or country"
      /></span>
      <label class="k" for="pick-provider">Provider</label>
      <select id="pick-provider" v-model="provider" class="select">
        <option value="">All providers</option>
        <option v-for="p in providers" :key="p" :value="p">{{ p }}</option>
      </select>
      <div class="k">Uplink</div>
      <div class="uplink-filters" role="group" aria-label="Show sites by uplink">
        <button
          v-for="f in UPLINK_FILTERS"
          :key="f.id"
          class="seg"
          :aria-pressed="showKinds[f.id]"
          @click="showKinds[f.id] = !showKinds[f.id]"
        >
          {{ f.label }}<span class="n">{{ kindCount(f.id) }}</span>
        </button>
      </div>
      <p v-if="doc.commanding" class="note">
        This mission delivers commands by uplink. Receive-only sites never carry
        commands. Planning assumes a site with an undocumented uplink can
        transmit; its station is marked "uplink assumed" and the run records the
        assumption. Untick "Can uplink commands" on a station if you know
        otherwise.
      </p>
    </div>
  </Section>

  <Section
    v-for="[p, sites] in groups"
    :key="p"
    :title="p"
    :aside="`${sites.length}`"
  >
    <div class="props">
      <div class="list">
        <label
          v-for="s in sites"
          :key="s.id"
          :class="['li', 'site', { off: inMission.has(s.id) }]"
          :title="s.notes ?? undefined"
        >
          <input
            type="checkbox"
            :disabled="inMission.has(s.id)"
            :checked="inMission.has(s.id) || store.stationPick.includes(s.id)"
            @change="toggle(s.id, ($event.target as HTMLInputElement).checked)"
          />
          <span class="site-main">
            <span class="site-name"
              >{{ s.name
              }}<span v-if="s.status" class="tag">{{ s.status }}</span></span
            >
            <span class="site-sub">
              {{ s.country ?? "—" }} · {{ fmtLat(s.latitude_deg) }}
              {{ fmtLon(s.longitude_deg)
              }}{{ s.precision === "city" ? " (town)" : "" }} ·
              {{ inMission.has(s.id) ? "in this mission" : uplinkNote(s) }}
            </span>
          </span>
          <span class="bands mono">{{
            s.bands.map(bandLabel).join(" ") || "bands ?"
          }}</span>
        </label>
      </div>
      <div class="actions full">
        <button class="btn" @click="pickAll(sites)">Tick all {{ p }}</button>
      </div>
    </div>
  </Section>
  <Section v-if="!groups.length" title="No matches">
    <p class="note pad">Nothing matches that filter.</p>
  </Section>

  <Section title="About this catalog" :open="false">
    <div class="props">
      <p class="note full">
        Positions and bands come from public sources (each station keeps its
        links). "(town)" marks a position known only to the nearby town, a few
        kilometres out, which barely changes pass times. ↑ is uplink, ↓
        downlink, ? undocumented.
      </p>
      <p class="note full">
        Need a site that isn't listed? Add a custom station and set its
        position, or right-click the map.
      </p>
      <div class="actions full">
        <button class="btn" @click="addMissionItem(study.id, 'station')">
          Add a custom station
        </button>
      </div>
    </div>
  </Section>
</template>

<style scoped>
.site {
  display: grid;
  grid-template-columns: auto 1fr auto;
  gap: 8px;
  align-items: center;
  cursor: pointer;
}
.site.off {
  opacity: 0.55;
  cursor: default;
}
.site input {
  margin: 0;
}
.site-main {
  display: flex;
  flex-direction: column;
  min-width: 0;
}
.site-name {
  color: var(--fg);
}
.site-sub {
  color: var(--fg3);
  font-size: 11px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}
.bands {
  color: var(--fg2);
  font-size: 10.5px;
  white-space: nowrap;
}
.tag {
  margin-left: 6px;
  padding: 0 4px;
  border: 1px solid var(--line);
  border-radius: 3px;
  color: var(--fg3);
  font-size: 10px;
}
.pad {
  padding: 0 16px 8px;
}
.uplink-filters {
  display: flex;
  flex-wrap: wrap;
  gap: 4px;
}
</style>
