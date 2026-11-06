<script setup lang="ts">
import { computed } from "vue"
import { store } from "../store"
import { fmtUTC, shortId } from "../format"
import { cursor } from "./cursor"

const run = computed(() => store.run)
</script>

<template>
  <footer class="statusbar">
    <span :class="{ offline: !store.connected }"
      ><span :class="['dot', store.connected ? 'ok' : 'warn']"></span>orbital_dynamics <b>{{ store.libraryVersion }}</b
      ><template v-if="!store.connected"> · reconnecting…</template></span
    >
    <span v-if="run" class="hide-xs">run {{ shortId(run.id) }} · {{ run.status === "completed" ? "completed" : run.phase.toLowerCase() }}</span>
    <span v-if="run?.mission.max_step_s" class="hide-xs">J2 · RK4 · {{ run.mission.max_step_s }} s step</span>
    <span class="grow hide-xs">{{ cursor.text }}</span>
    <span v-if="run" class="hide-xs">{{ fmtUTC(run.epoch_s + store.t) }}</span>
  </footer>
</template>
