<script setup lang="ts">
import { computed } from "vue"
import Icon from "./Icon.vue"
import { store, openStudy, hasDraft, runOpenStudy, play, setStage, setPanel, setTheme, showMenu, openStudyById } from "../store"
import { MOD, clockLabel } from "../commands"
import { fmtT, fmtUTC } from "../format"

const study = computed(openStudy)
const changes = computed(() => (study.value ? Object.keys(store.drafts[`study:${study.value.id}`] ?? {}).length : 0))
const run = computed(() => store.run)
const chip = computed(() => {
  const r = run.value
  if (!r) return study.value ? { tone: "", text: "No runs yet" } : null
  if (r.status === "completed") return { tone: "ok", text: "Completed" }
  if (r.status === "failed") return { tone: "bad", text: "Failed" }
  return { tone: "run", text: r.phase }
})
const busy = computed(() => store.starting || store.saving || (!!run.value && ["queued", "running"].includes(run.value.status)))

const SPEEDS = [5, 10, 20, 60, 120]
function speedMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  showMenu(r.left, r.bottom + 4, [
    { heading: "Playback speed" },
    ...SPEEDS.map((v) => ({ label: `${store.speed === v ? "✓ " : "   "}${v}×`, run: () => (store.speed = v) })),
  ])
}

function studyMenu(e: MouseEvent) {
  const r = (e.currentTarget as HTMLElement).getBoundingClientRect()
  showMenu(r.left, r.bottom + 4, [
    { heading: "Studies" },
    ...store.studies.map((s) => ({ label: s.name, run: () => openStudyById(s.id) })),
  ])
}
</script>

<template>
  <header class="toolbar">
    <div class="brand">
      <svg viewBox="0 0 20 20" aria-hidden="true">
        <circle cx="10" cy="10" r="3.4" fill="var(--sun)" />
        <ellipse cx="10" cy="10" rx="8.6" ry="3.6" transform="rotate(-30 10 10)" fill="none" stroke="var(--fg2)" stroke-width="1.3" />
      </svg>
      <span class="wordmark">Orbital Workbench</span>
    </div>
    <div class="sep hide-xs"></div>
    <span v-if="store.workspace !== 'missions'" class="crumb">{{ store.workspace === "catalog" ? "Catalog" : "Spacecraft" }}</span>
    <template v-if="store.workspace === 'missions'">
    <button class="tbtn study-switch" aria-haspopup="menu" @click="studyMenu">
      <span>{{ study?.name ?? "Choose a study" }}</span><Icon name="chev" />
    </button>
    <span v-if="study && hasDraft(`study:${study.id}`)" class="badge">{{ changes === 1 ? "1 change" : `${changes} changes` }}</span>
    <button class="run-btn" :disabled="!study || busy" :title="`Run study (${MOD}↵)`" @click="runOpenStudy">
      <Icon name="play" />{{ study && hasDraft(`study:${study.id}`) ? "Save & run" : "Run" }}<kbd>{{ MOD }}↵</kbd>
    </button>
    <span v-if="chip" class="status-chip"><span :class="['dot', chip.tone]"></span><span class="txt">{{ chip.text }}</span></span>

    <div class="transport">
      <button class="tbtn icon" :disabled="!run || run.stages.length < 2" title="Previous stage ([)" @click="setStage(store.stage - 1)"><Icon name="back" /></button>
      <button id="play" class="tbtn icon" :disabled="!run?.tracks.length" title="Play / pause (Space)" @click="play()"><Icon :name="store.playing ? 'pause' : 'play'" /></button>
      <span class="clock-xs" title="Elapsed time">{{ fmtT(run ? store.t : 0) }}</span>
      <button class="tbtn icon" :disabled="!run || run.stages.length < 2" title="Next stage (])" @click="setStage(store.stage + 1)"><Icon name="fwd" /></button>
      <div class="clock">
        <b>{{ clockLabel() }}</b>
        <span>{{ run ? fmtUTC(run.epoch_s + store.t) : "—" }}</span>
      </div>
      <select v-model.number="store.speed" class="speed" aria-label="Playback speed">
        <option v-for="s in SPEEDS" :key="s" :value="s">{{ s }}×</option>
      </select>
      <button class="tbtn speed-xs" aria-haspopup="menu" :aria-label="`Playback speed ${store.speed}×`" @click="speedMenu">{{ store.speed }}×</button>
    </div>
    </template>
    <span v-else class="grow-spacer"></span>

    <button class="search-btn" title="Command palette" @click="store.palette = true">
      <Icon name="search" /><span class="lbl">Search or run a command</span><kbd>{{ MOD }}K</kbd>
    </button>
    <div class="sep hide-xs"></div>
    <button v-if="store.workspace === 'missions'" class="tbtn icon" :aria-pressed="store.panels.left" :title="`Toggle explorer (${MOD}B)`" @click="setPanel('left')"><Icon name="left" /></button>
    <button v-if="store.workspace === 'missions'" class="tbtn icon hide-xs" :aria-pressed="store.panels.bottom" :title="`Toggle panel (${MOD}J)`" @click="setPanel('bottom')"><Icon name="bottom" /></button>
    <button v-if="store.workspace === 'missions'" class="tbtn icon" :aria-pressed="store.panels.right" :title="`Toggle inspector (${MOD}I)`" @click="setPanel('right')"><Icon name="right" /></button>
    <button class="tbtn icon hide-xs" title="Switch theme" @click="setTheme()"><Icon name="theme" /></button>
  </header>
</template>
