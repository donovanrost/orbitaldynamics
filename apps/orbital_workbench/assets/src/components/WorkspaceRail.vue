<script setup lang="ts">
import { store, setWorkspace } from "../store"
import type { WorkspaceId } from "../types"

const items: { id: WorkspaceId; label: string }[] = [
  { id: "missions", label: "Missions" },
  { id: "spacecraft", label: "Spacecraft" },
  { id: "catalog", label: "Catalog" },
]
</script>

<template>
  <nav class="rail" aria-label="Workspaces">
    <button v-for="w in items" :key="w.id" :title="w.label" :aria-label="w.label" :aria-pressed="store.workspace === w.id" @click="setWorkspace(w.id)">
      <svg v-if="w.id === 'missions'" viewBox="0 0 20 20"><circle cx="10" cy="10" r="7" /><path d="M3 10h14M10 3c3 3 3 11 0 14M10 3c-3 3-3 11 0 14" /></svg>
      <svg v-else-if="w.id === 'spacecraft'" viewBox="0 0 20 20"><rect x="7.5" y="7.5" width="5" height="5" rx="1" /><path d="M2 8.5h5.5M12.5 11.5H18M2 6v5M18 9v5M10 12.5V17" /></svg>
      <svg v-else viewBox="0 0 20 20"><rect x="3" y="3" width="6" height="6" rx="1" /><rect x="11" y="3" width="6" height="6" rx="1" /><rect x="3" y="11" width="6" height="6" rx="1" /><rect x="11" y="11" width="6" height="6" rx="1" /></svg>
    </button>
  </nav>
</template>
