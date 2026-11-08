<script setup lang="ts">
import { computed, reactive } from "vue"
import Icon from "./Icon.vue"
import {
  store, openStudy, studyRuns, isSelected, hasDraft, select, setStage, openRun, openStudyById, showMenu, reviewing,
  createDesign, createMission, runOpenStudy, addMissionItem, deleteMissionItem, type MenuItem,
} from "../store"
import { groupAssets, itemDrafted, stationUplink, type ItemKind } from "../mission"
import { requestState, assetToken } from "../domain"
import { fmtRunTime, humanize, shortId } from "../format"
import { mapControls, setTab } from "../commands"

const collapsed = reactive<Record<string, boolean>>({})
const study = computed(openStudy)
const run = computed(() => (store.run && store.run.study_id === store.openStudyId ? store.run : null))
const runs = computed(() => studyRuns(store.openStudyId))
// Review lists what the open run contains; editing lists the mission document.
const review = computed(reviewing)
const dot = (s: string) => (s === "scheduled" || s === "completed" ? "ok" : s === "unfulfilled" ? "warn" : "")
const runDot = (s: string) => (s === "completed" ? "ok" : s === "failed" ? "bad" : "run")

function menu(e: MouseEvent, items: MenuItem[]) {
  e.preventDefault()
  showMenu(e.clientX, e.clientY, items)
}
function headerMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  showMenu(r.left, r.bottom + 4, [
    { label: "New spacecraft design", run: () => createDesign() },
    { heading: "New mission from" },
    ...store.spacecraft.map((c) => ({ label: c.name, run: () => createMission(c) })),
    { sep: true },
    { label: "Collapse all", run: () => Object.assign(collapsed, { study: true, runs: true, library: true }) },
    { label: "Expand all", run: () => Object.keys(collapsed).forEach((k) => delete collapsed[k]) },
  ])
}
const toggle = (k: string) => (collapsed[k] = !collapsed[k])

// Mission studies list what the document defines; results from the open run decorate it.
const doc = computed(() => study.value?.document ?? null)
const drafts = computed(() => (study.value ? store.drafts[`study:${study.value.id}`] : undefined))
const edited = (kind: ItemKind, id: string) => itemDrafted(drafts.value, kind, id)
const designName = (id: string) => store.spacecraft.find((c) => c.id === id)?.name.split(" ·")[0] ?? "missing design"
const targetName = (id: string) => doc.value?.targets.find((t) => t.id === id)?.name ?? id
const runHas = (kind: "asset" | "request", id: string) =>
  !!run.value && (kind === "asset" ? run.value.assets.some((a) => a.id === id) : run.value.requests.some((r) => r.id === id))
const add = (kind: ItemKind, opts = {}) => study.value && addMissionItem(study.value.id, kind, opts)
function itemMenu(e: MouseEvent, kind: ItemKind, id: string) {
  const sid = study.value!.id
  menu(e, [
    { label: "Inspect", run: () => select({ kind, id }) },
    ...(kind === "request" && runHas("request", id)
      ? [{ label: "Show in timeline", run: () => (setTab("timeline"), select({ kind: "request", id }, { reveal: true })) }]
      : []),
    ...(kind === "target" ? [{ label: "New request here", run: () => add("request", { target: id }) }] : []),
    { sep: true },
    { label: "Duplicate", run: () => add(kind, { from: id }) },
    { label: "Delete", run: () => deleteMissionItem(sid, kind, id) },
  ])
}
</script>

<template>
  <div class="pane-head">
    <span class="pane-title">Explorer</span>
    <button class="tbtn icon" title="Explorer actions" @click="headerMenu"><Icon name="more" /></button>
  </div>
  <div class="scroll">
    <nav class="tree">
      <template v-if="study">
        <button :class="['tgroup', { collapsed: collapsed.study }]" @click="toggle('study')"><Icon name="chev" />Study</button>
        <template v-if="!collapsed.study">
          <button
            :class="['titem', { sel: isSelected('study', study.id) }]"
            style="--d: 0"
            @click="select({ kind: 'study', id: study.id })"
            @contextmenu="menu($event, [{ label: 'Inspect', run: () => select({ kind: 'study', id: study!.id }) }, { label: 'Run study', kbd: '⌘↵', run: runOpenStudy }])"
          >
            <span class="glyph">◎</span><span class="name">{{ study.name }}</span>
            <span class="meta"><span v-if="hasDraft(`study:${study.id}`)" style="color: var(--sun)">●</span><template v-else>{{ study.kind === "operations" ? "scenario" : study.kind === "mission" ? doc?.fidelity : "study" }}</template></span>
          </button>
          <template v-if="doc && !review">
            <div class="titem thead" style="--d: 1"><span class="name">Fleet</span><span class="meta">{{ doc.fleet.length }}</span><button class="add" title="Add a fleet group" aria-label="Add a fleet group" @click="add('fleet')">+</button></div>
            <template v-for="g in doc.fleet" :key="g.id">
              <button
                :class="['titem', 'doc', { sel: isSelected('fleet', g.id) }]"
                style="--d: 2"
                @click="select({ kind: 'fleet', id: g.id })"
                @contextmenu="itemMenu($event, 'fleet', g.id)"
              >
                <span v-if="g.count === 1 && run && runHas('asset', g.id)" class="swatch" :style="{ background: `var(${assetToken(run, g.id)})` }"></span>
                <span v-else class="glyph">◇</span>
                <span class="name">{{ g.id }}</span>
                <span class="meta"><span v-if="edited('fleet', g.id)" class="dirty">●</span>{{ g.count > 1 ? `×${g.count} · ` : "" }}{{ designName(g.design_id) }}</span>
              </button>
              <template v-if="g.count > 1 && run">
                <button
                  v-for="aid in groupAssets(g).filter((x) => runHas('asset', x))"
                  :key="aid"
                  :class="['titem', { sel: isSelected('asset', aid) }]"
                  style="--d: 3"
                  @click="select({ kind: 'asset', id: aid })"
                >
                  <span class="swatch" :style="{ background: `var(${assetToken(run, aid)})` }"></span><span class="name">{{ aid }}</span>
                </button>
              </template>
            </template>
            <div class="titem thead" style="--d: 1" @contextmenu="menu($event, [{ label: 'Add a target', run: () => add('target') }, { label: 'Generate a grid of targets…', run: () => select({ kind: 'generate' }) }])"><span class="name">Targets</span><span class="meta">{{ doc.targets.length }}</span><button class="add" title="Add a target" aria-label="Add a target" @click="add('target')">+</button></div>
            <button
              v-for="t in doc.targets"
              :key="t.id"
              :class="['titem', 'doc', { sel: isSelected('target', t.id) }]"
              style="--d: 2"
              @click="select({ kind: 'target', id: t.id })"
              @contextmenu="itemMenu($event, 'target', t.id)"
            >
              <span class="glyph">⌖</span><span class="name">{{ t.name }}</span>
              <span class="meta"><span v-if="edited('target', t.id)" class="dirty">●</span>{{ t.latitude_deg.toFixed(1) }}°, {{ t.longitude_deg.toFixed(1) }}°</span>
            </button>
            <div
              class="titem thead"
              style="--d: 1"
              @contextmenu="menu($event, [{ label: 'Choose from the catalog…', run: () => select({ kind: 'pick-stations' }) }, { label: 'Add a custom station', run: () => add('station') }])"
            >
              <span class="name">Ground stations</span><span class="meta">{{ doc.stations?.length ?? 0 }}</span>
              <button class="add" title="Choose ground stations from the catalog" aria-label="Choose ground stations" @click="select({ kind: 'pick-stations' })">+</button>
            </div>
            <button v-if="!doc.stations?.length" class="titem empty" style="--d: 2" title="Known commercial sites, for uplinks and coverage" @click="select({ kind: 'pick-stations' })">
              <span class="glyph">+</span><span class="name">Choose ground stations</span>
            </button>
            <button
              v-for="st in doc.stations ?? []"
              :key="st.id"
              :class="['titem', 'doc', { sel: isSelected('station', st.id) }]"
              style="--d: 2"
              @click="select({ kind: 'station', id: st.id })"
              @contextmenu="itemMenu($event, 'station', st.id)"
            >
              <span class="glyph">▲</span><span class="name">{{ st.name }}</span>
              <span class="meta" :title="stationUplink(st).label"
                ><span v-if="edited('station', st.id)" class="dirty">●</span
                ><span v-if="doc.commanding" :class="['up', stationUplink(st).tone]">{{ stationUplink(st).short }} · </span>{{ st.latitude_deg.toFixed(1) }}°, {{ st.longitude_deg.toFixed(1) }}°</span
              >
            </button>
            <div class="titem thead" style="--d: 1" @contextmenu="menu($event, [{ label: 'Add a request', run: () => add('request') }, { label: 'Generate requests…', run: () => select({ kind: 'generate' }) }])"><span class="name">Requests</span><span class="meta">{{ doc.requests.length }}</span><button class="add" title="Add a request" aria-label="Add a request" @click="add('request')">+</button></div>
            <button
              v-for="r in doc.requests"
              :key="r.id"
              :class="['titem', 'doc', { sel: isSelected('request', r.id) }]"
              style="--d: 2"
              @click="select({ kind: 'request', id: r.id })"
              @contextmenu="itemMenu($event, 'request', r.id)"
            >
              <span :class="['dot', run && runHas('request', r.id) ? dot(requestState(run, store.stage, r.id).status) : '']"></span><span class="name">{{ r.id }}</span>
              <span class="meta"><span v-if="edited('request', r.id)" class="dirty">●</span>{{ targetName(r.target) }}</span>
            </button>
          </template>
          <template v-else-if="run && run.assets.length">
            <div class="titem" style="--d: 1; cursor: default"><span class="glyph">▾</span><span class="name">Fleet</span><span class="meta">{{ run.assets.length }}</span></div>
            <button
              v-for="a in run.assets"
              :key="a.id"
              :class="['titem', { sel: isSelected('asset', a.id) }]"
              style="--d: 2"
              @click="select({ kind: 'asset', id: a.id })"
              @contextmenu="menu($event, [{ label: 'Inspect', run: () => select({ kind: 'asset', id: a.id }) }, { label: 'Focus on map', kbd: 'F', run: () => (select({ kind: 'asset', id: a.id }), mapControls.focus()) }])"
            >
              <span class="swatch" :style="{ background: `var(${assetToken(run, a.id)})` }"></span><span class="name">{{ a.id }}</span><span class="meta">{{ a.altitude_km }} km</span>
            </button>
            <div class="titem" style="--d: 1; cursor: default"><span class="glyph">▾</span><span class="name">Requests</span><span class="meta">{{ run.requests.length }}</span></div>
            <button
              v-for="r in run.requests"
              :key="r.id"
              :class="['titem', 'doc', { sel: isSelected('request', r.id) }]"
              style="--d: 2"
              @click="select({ kind: 'request', id: r.id })"
              @contextmenu="menu($event, [{ label: 'Inspect', run: () => select({ kind: 'request', id: r.id }) }, { label: 'Show in timeline', run: () => (setTab('timeline'), select({ kind: 'request', id: r.id }, { reveal: true })) }, { label: 'Focus on map', run: () => (select({ kind: 'request', id: r.id }), mapControls.focus()) }])"
            >
              <span :class="['dot', dot(requestState(run, store.stage, r.id).status)]"></span><span class="name">{{ r.id }}</span><span class="meta">{{ r.target }}</span>
            </button>
            <template v-if="run.stages.length > 1">
              <button class="titem" style="--d: 1" @click="store.view = 'diff'"><span class="glyph">▾</span><span class="name">Scenario</span><span class="meta">{{ run.stages.length }} stages</span></button>
              <button
                v-for="(s, i) in run.stages"
                :key="i"
                :class="['titem', { 'current-stage': i === store.stage }]"
                style="--d: 2"
                @click="setStage(i)"
              >
                <span class="stage-n">{{ i + 1 }}</span><span class="name">{{ s.name }}</span><span class="meta">{{ s.activities.length ? `${s.activities.length} svc` : "" }}</span>
              </button>
            </template>
          </template>
        </template>

        <button :class="['tgroup', { collapsed: collapsed.runs }]" @click="toggle('runs')"><Icon name="chev" />Runs<span class="count">{{ runs.length }}</span></button>
        <template v-if="!collapsed.runs">
          <button
            v-for="(r, i) in runs"
            :key="r.id"
            :class="['titem', { sel: isSelected('run', r.id) }]"
            style="--d: 0"
            :title="`${shortId(r.id)} · ${r.error ?? r.phase}`"
            @click="store.run?.id === r.id ? select({ kind: 'run', id: r.id }) : openRun(r.id, { push: true })"
          >
            <span :class="['dot', runDot(r.status)]"></span><span class="name">{{ fmtRunTime(r.inserted_at) }}</span>
            <span class="meta">{{ store.run?.id === r.id ? "open" : i === 0 ? "latest" : r.status === "completed" ? "" : humanize(r.status) }}</span>
          </button>
          <button v-if="runs.length > 1" class="titem empty" style="--d: 0" @click="store.view = 'runs'">Compare runs…</button>
          <p v-if="!runs.length" class="empty">No runs yet. Press Run to start one.</p>
        </template>
      </template>

      <button :class="['tgroup', { collapsed: collapsed.library }]" @click="toggle('library')"><Icon name="chev" />Library</button>
      <template v-if="!collapsed.library">
        <div class="titem" style="--d: 0; cursor: default"><span class="name" style="color: var(--fg3)">Spacecraft designs</span></div>
        <button
          v-for="c in store.spacecraft"
          :key="c.id"
          :class="['titem', { sel: isSelected('design', c.id) }]"
          style="--d: 1"
          @click="select({ kind: 'design', id: c.id })"
          @contextmenu="menu($event, [{ label: 'Inspect', run: () => select({ kind: 'design', id: c.id }) }, { label: 'New mission from design', run: () => createMission(c) }, { label: 'Duplicate design', run: () => createDesign(c) }])"
        >
          <span class="glyph">◇</span><span class="name">{{ c.name }}</span>
          <span class="meta"><span v-if="hasDraft(`design:${c.id}`)" style="color: var(--sun)">●</span><template v-else>{{ c.params.altitude_km }} km</template></span>
        </button>
        <div class="titem" style="--d: 0; cursor: default"><span class="name" style="color: var(--fg3)">Studies</span></div>
        <button
          v-for="s in store.studies"
          :key="s.id"
          :class="['titem', { sel: s.id === store.openStudyId && isSelected('study', s.id) }]"
          style="--d: 1"
          @click="openStudyById(s.id)"
        >
          <span class="glyph">◎</span><span class="name">{{ s.name }}</span><span class="meta">{{ studyRuns(s.id).length }} runs</span>
        </button>
      </template>
    </nav>
  </div>
</template>
