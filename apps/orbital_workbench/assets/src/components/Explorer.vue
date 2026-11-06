<script setup lang="ts">
import { computed, reactive } from "vue"
import Icon from "./Icon.vue"
import {
  store, openStudy, studyRuns, isSelected, hasDraft, select, setStage, openRun, openStudyById, showMenu,
  createDesign, createStudyFromDesign, runOpenStudy, type MenuItem,
} from "../store"
import { requestState, assetToken } from "../domain"
import { fmtAgo, humanize, shortId } from "../format"
import { mapControls, setTab } from "../commands"

const collapsed = reactive<Record<string, boolean>>({})
const study = computed(openStudy)
const run = computed(() => (store.run && store.run.study_id === store.openStudyId ? store.run : null))
const runs = computed(() => studyRuns(store.openStudyId))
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
    { sep: true },
    { label: "Collapse all", run: () => Object.assign(collapsed, { study: true, runs: true, library: true }) },
    { label: "Expand all", run: () => Object.keys(collapsed).forEach((k) => delete collapsed[k]) },
  ])
}
const toggle = (k: string) => (collapsed[k] = !collapsed[k])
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
            <span class="meta"><span v-if="hasDraft(`study:${study.id}`)" style="color: var(--sun)">●</span><template v-else>{{ study.kind === "operations" ? "scenario" : "study" }}</template></span>
          </button>
          <template v-if="run && run.assets.length">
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
              :class="['titem', { sel: isSelected('request', r.id) }]"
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
            v-for="r in runs"
            :key="r.id"
            :class="['titem', { sel: isSelected('run', r.id) }]"
            style="--d: 0"
            :title="r.error ?? r.phase"
            @click="store.run?.id === r.id ? select({ kind: 'run', id: r.id }) : openRun(r.id, { push: true })"
          >
            <span :class="['dot', runDot(r.status)]"></span><span class="name mono">{{ shortId(r.id) }}</span>
            <span class="meta">{{ store.run?.id === r.id ? "open" : r.status === "completed" ? fmtAgo(r.inserted_at) : humanize(r.status) }}</span>
          </button>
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
          @contextmenu="menu($event, [{ label: 'Inspect', run: () => select({ kind: 'design', id: c.id }) }, { label: 'New study from design', run: () => createStudyFromDesign(c) }, { label: 'Duplicate design', run: () => createDesign(c) }])"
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
