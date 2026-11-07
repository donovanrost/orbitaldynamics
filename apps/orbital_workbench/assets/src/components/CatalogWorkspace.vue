<script setup lang="ts">
import { computed } from "vue"
import Splitter from "./Splitter.vue"
import ComponentInspector from "./inspect/ComponentInspector.vue"
import { store, kindOf, createComponent } from "../store"
import { fmtNum } from "../format"
import type { Component, ComponentKind, FieldSpec } from "../types"

const SOLAR = 1361
const cat = store.catalog
const kind = computed(() => kindOf(cat.kind) ?? store.componentKinds[0])
const groups = computed(() => [...new Set(store.componentKinds.map((k) => k.group))])
const value = (c: Component, f: string) => c.datasheet[f]?.value ?? null

// Columns a parts engineer compares on, derived from datasheet values.
type Column = (FieldSpec & { derived?: false }) | { id: string; label: string; unit: string; used: true; derived: true; f: (c: Component) => number | null }
const ratio = (a: number | null, b: number | null) => (a != null && b ? a / b : null)
const peak = (c: Component) => {
  const [a, e] = [value(c, "area_m2"), value(c, "cell_efficiency")]
  return a != null && e != null ? a * e * SOLAR * (value(c, "conditioning_efficiency") ?? 1) : null
}
const DERIVED: Record<string, Column[]> = {
  battery: [{ id: "wh_per_kg", label: "Energy density", unit: "Wh/kg", used: true, derived: true, f: (c) => ratio(value(c, "capacity_wh"), value(c, "mass_kg")) }],
  solar_panel: [
    { id: "peak_w", label: "Peak power", unit: "W", used: true, derived: true, f: peak },
    { id: "w_per_kg", label: "Specific power", unit: "W/kg", used: true, derived: true, f: (c) => ratio(peak(c), value(c, "mass_kg")) },
  ],
  reaction_wheel: [{ id: "nms_per_kg", label: "Momentum / mass", unit: "N·m·s/kg", used: true, derived: true, f: (c) => ratio(value(c, "momentum_capacity_nms"), value(c, "mass_kg")) }],
}
const columns = computed<Column[]>(() => [...(kind.value?.fields ?? []).filter((f) => f.used || cat.showRecorded), ...(DERIVED[cat.kind] ?? [])])
const cell = (c: Component, col: Column) => (col.derived ? col.f(c) : value(c, col.id))
const unitOf = (u: string) => (u === "fraction" ? "" : u)

const filters = computed(() => (cat.filters[cat.kind] ??= {}))
const rows = computed(() => {
  const k = kind.value
  const s = cat.search.trim().toLowerCase()
  if (!k) return []
  const sortCol = columns.value.find((c) => c.id === cat.sort.col)
  return store.components
    .filter((c) => c.kind === k.id && cat.origins[c.origin])
    .filter((c) => !s || [c.name, c.manufacturer, c.part_number].some((x) => (x ?? "").toLowerCase().includes(s)))
    .filter((c) => !cat.verifiedOnly || k.fields.filter((f) => f.used).every((f) => c.datasheet[f.id]?.verified))
    .filter((c) =>
      Object.entries(filters.value).every(([f, [lo, hi]]) => {
        const v = value(c, f)
        return (lo === "" || (v != null && v >= Number(lo))) && (hi === "" || (v != null && v <= Number(hi)))
      }),
    )
    .sort((a, b) => {
      if (!sortCol) return a.name.localeCompare(b.name) * cat.sort.dir
      return ((cell(a, sortCol) ?? -Infinity) - (cell(b, sortCol) ?? -Infinity)) * cat.sort.dir
    })
})
const sortBy = (id: string) => (cat.sort = cat.sort.col === id ? { col: id, dir: -cat.sort.dir } : { col: id, dir: id === "name" ? 1 : -1 })
const setRange = (f: string, i: 0 | 1, v: string) => {
  const r = (filters.value[f] ??= ["", ""])
  r[i] = v.trim()
}
const togglePin = (id: string) => (cat.pinned = cat.pinned.includes(id) ? cat.pinned.filter((x) => x !== id) : [...cat.pinned, id])
const marker = (c: Component, col: Column) => {
  if (col.derived) return { cls: "", title: "Derived from datasheet values" }
  const e = c.datasheet[col.id]
  if (!e) return { cls: "", title: "Not on the datasheet" }
  if (c.origin === "built_in") return { cls: "", title: "Illustrative generic value" }
  if (!e.source) return { cls: "nosrc", title: "No source document" }
  return e.verified ? { cls: "", title: "Verified against its source" } : { cls: "unv", title: "Not yet verified against its source" }
}
const usedIn = (c: Component) => c.used_by.map((d) => d.name.split(" ·")[0]).join(", ")

// Compare tray: the pinned parts of this kind, best value per row highlighted.
const pinned = computed(() => cat.pinned.map((id) => store.components.find((c) => c.id === id)).filter((c): c is Component => !!c && c.kind === cat.kind))
const LOWER_IS_BETTER = ["mass_kg", "steady_power_w", "peak_power_w", "jitter_nm", "degradation_pct_year"]
function best(col: Column): number | null {
  const vs = pinned.value.map((c) => cell(c, col)).filter((v): v is number => v != null)
  // Only highlight a value that actually wins; a tie across every pinned part isn't a best.
  if (vs.length < 2 || vs.every((v) => v === vs[0])) return null
  return LOWER_IS_BETTER.includes(col.id) ? Math.min(...vs) : Math.max(...vs)
}
const countOf = (k: ComponentKind) => store.components.filter((c) => c.kind === k.id).length
const selectKind = (id: string) => {
  cat.kind = id
  cat.sort = { col: "name", dir: 1 }
}
</script>

<template>
  <section class="ws" aria-label="Catalog">
    <aside class="side left">
      <div class="pane-head"><span class="pane-title">Catalog</span></div>
      <div class="scroll">
        <div class="facet">
          <template v-for="g in groups" :key="g">
            <h3>{{ g }}</h3>
            <button v-for="k in store.componentKinds.filter((x) => x.group === g)" :key="k.id" class="kindbtn" :aria-pressed="k.id === cat.kind" @click="selectKind(k.id)">
              {{ k.label }}<span class="n">{{ countOf(k) }}</span>
            </button>
          </template>
        </div>
        <div v-if="kind" class="facet">
          <h3>Filter {{ kind.label.toLowerCase() }}s</h3>
          <div v-for="f in kind.fields.filter((x) => x.used)" :key="f.id" class="range">
            <span>{{ f.label }} <span class="u">{{ f.unit === "fraction" ? "0–1" : f.unit }}</span></span>
            <input :id="`flt-${f.id}-min`" placeholder="min" :value="filters[f.id]?.[0] ?? ''" :aria-label="`${f.label} minimum`" @change="setRange(f.id, 0, ($event.target as HTMLInputElement).value)" />
            <input :id="`flt-${f.id}-max`" placeholder="max" :value="filters[f.id]?.[1] ?? ''" :aria-label="`${f.label} maximum`" @change="setRange(f.id, 1, ($event.target as HTMLInputElement).value)" />
          </div>
          <h3>Show</h3>
          <label class="check"><input v-model="cat.origins.built_in" type="checkbox" /> Built-in generic parts</label>
          <label class="check"><input v-model="cat.origins.team" type="checkbox" /> Your team's parts</label>
          <label class="check"><input v-model="cat.verifiedOnly" type="checkbox" /> Every model value verified</label>
          <label class="check"><input v-model="cat.showRecorded" type="checkbox" /> Columns the model ignores</label>
        </div>
      </div>
      <Splitter edge="left" />
    </aside>

    <div class="center">
      <div class="ws-head">
        <h1>{{ kind?.label }}s</h1>
        <span class="sub">{{ rows.length }} of {{ kind ? countOf(kind) : 0 }} · feeds the {{ kind?.model.library_model }} model</span>
        <input v-model="cat.search" class="search grow" placeholder="Filter by name, maker or part number" aria-label="Filter parts" />
        <button class="btn" @click="kind && createComponent(kind.id)">New {{ kind?.label.toLowerCase() }}</button>
      </div>
      <div class="ws-body">
        <table class="parts">
          <thead>
            <tr>
              <th style="width: 30px" title="Compare"></th>
              <th data-sort="name" :class="{ sorted: cat.sort.col === 'name' }" @click="sortBy('name')">Part{{ cat.sort.col === "name" ? (cat.sort.dir > 0 ? " ↑" : " ↓") : "" }}<span class="unit">{{ "\u00a0" }}</span></th>
              <th v-for="col in columns" :key="col.id" data-sort :class="['num', { sorted: cat.sort.col === col.id, dim: !col.used }]" @click="sortBy(col.id)">
                {{ col.label }}{{ cat.sort.col === col.id ? (cat.sort.dir > 0 ? " ↑" : " ↓") : "" }}<span class="unit">{{ unitOf(col.unit) || "\u00a0" }}</span>
              </th>
              <th>Used in<span class="unit">{{ "\u00a0" }}</span></th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="c in rows" :key="c.id" :class="{ sel: cat.part === c.id }" @click="cat.part = c.id">
              <td @click.stop><input class="pin" type="checkbox" :checked="cat.pinned.includes(c.id)" :aria-label="`Compare ${c.name}`" @change="togglePin(c.id)" /></td>
              <td class="strong">{{ c.name }}<span :class="['origin', { team: c.origin === 'team' }]">{{ c.origin === "team" ? "team" : "generic" }}</span></td>
              <td v-for="col in columns" :key="col.id" :class="['num', { dim: !col.used }]">
                <span :class="marker(c, col).cls" :title="marker(c, col).title">{{ cell(c, col) == null ? "—" : fmtNum(cell(c, col), 3) }}</span>
              </td>
              <td>{{ usedIn(c) || "—" }}</td>
            </tr>
            <tr v-if="!rows.length"><td :colspan="columns.length + 3">No {{ kind?.label.toLowerCase() }}s match these filters.</td></tr>
          </tbody>
        </table>
      </div>
      <div class="bottom">
        <Splitter edge="bottom" />
        <div class="btabs">
          <button class="btab" aria-selected="true">Compare <span class="n">{{ pinned.length || "" }}</span></button>
          <span style="margin-left: auto; align-self: center; color: var(--fg3); font-size: 11.5px; padding-right: 8px">Tick parts in the table to compare them</span>
        </div>
        <div class="bbody">
          <div class="tray">
            <p v-if="pinned.length < 2" class="empty">
              {{ pinned.length ? `${pinned[0].name} is pinned. Tick another ${kind?.label.toLowerCase()} to compare.` : `Tick two or more ${kind?.label.toLowerCase()}s to compare them side by side.` }}
            </p>
            <table v-else>
              <thead><tr><th></th><th v-for="c in pinned" :key="c.id">{{ c.name }}</th></tr></thead>
              <tbody>
                <tr v-for="col in columns" :key="col.id" style="cursor: default">
                  <td>{{ col.label }} <span style="color: var(--fg3)">{{ unitOf(col.unit) }}</span></td>
                  <td v-for="c in pinned" :key="c.id" :class="['mono', { best: cell(c, col) != null && cell(c, col) === best(col) }]">{{ cell(c, col) == null ? "—" : fmtNum(cell(c, col), 3) }}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </div>
    </div>

    <aside class="side right">
      <Splitter edge="right" />
      <div class="pane-head"><span class="pane-title">Part</span></div>
      <div class="scroll">
        <div class="insp">
          <ComponentInspector v-if="cat.part && store.components.some((c) => c.id === cat.part)" :id="cat.part" :key="cat.part" />
          <p v-else class="empty">Select a part to see its datasheet, sources and model.</p>
        </div>
      </div>
    </aside>
  </section>
</template>
