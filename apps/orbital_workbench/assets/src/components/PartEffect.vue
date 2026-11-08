<script setup lang="ts">
import { computed } from "vue"
import { fmtNum } from "../format"
import type { Compiled, PartPreview } from "../types"

// What one part change does to a design, shown before it's applied.
const props = defineProps<{ title: string; subtitle?: string; base: Compiled["budgets"]; preview?: PartPreview; applyLabel: string; busy?: boolean }>()
const emit = defineEmits<{ apply: []; cancel: [] }>()

const rows = computed(() => {
  const p = props.preview?.budgets
  if (!p) return []
  const b = props.base
  const row = (label: string, was: number, now: number, unit: string, digits: number) => ({ label, was: fmtNum(was, digits), now: fmtNum(now, digits), unit, changed: Math.abs(now - was) > 1e-9 })
  return [
    row("Mass", b.mass_kg, p.mass_kg, "kg", 2),
    row("Usable energy", b.battery_usable_wh, p.battery_usable_wh, "Wh", 0),
    row("Solar peak", b.solar_peak_w, p.solar_peak_w, "W", 0),
    row("Steady load", b.steady_load_w, p.steady_load_w, "W", 1),
    row("Reaction wheels", b.wheel_count, p.wheel_count, "of 3", 0),
  ]
})
const issues = computed(() => (props.preview?.new_issues ?? []).filter((i) => i.severity !== "info"))
</script>

<template>
  <div class="effect" aria-live="polite">
    <div class="effect-head">
      <b>{{ title }}</b><span v-if="subtitle" class="sub">{{ subtitle }}</span>
    </div>
    <p v-if="!preview" class="sub">Computing the effect…</p>
    <template v-else>
      <div class="effect-grid">
        <template v-for="r in rows" :key="r.label">
          <span class="k">{{ r.label }}</span>
          <span :class="['v', 'mono', { changed: r.changed }]">{{ r.was }} → {{ r.now }} {{ r.unit }}</span>
        </template>
      </div>
      <p v-for="(i, n) in issues" :key="n" class="effect-issue">⚠ {{ i.message }}</p>
      <p v-if="!issues.length" class="effect-ok">✓ Adds no new coverage warnings.</p>
    </template>
    <div class="actions">
      <button class="btn primary" :disabled="!preview || busy" @click="emit('apply')">{{ applyLabel }}</button>
      <button class="btn" @click="emit('cancel')">Cancel</button>
    </div>
  </div>
</template>
