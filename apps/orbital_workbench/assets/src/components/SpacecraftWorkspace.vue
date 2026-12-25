<script setup lang="ts">
import { computed, ref, watch } from "vue"
import Splitter from "./Splitter.vue"
import PartPanel from "./PartPanel.vue"
import DesignInspector from "./inspect/DesignInspector.vue"
import LineInspector from "./inspect/LineInspector.vue"
import { store, componentById, buildFromParts, createDesign, createMission, setWorkspace, openStudyById, designUsers, openPartChange, closePartChange } from "../store"
import { detailedPlanning } from "../design"
import { fmtNum, humanize } from "../format"
import type { AssemblyPart } from "../types"

const craft = computed(() => store.spacecraft.find((s) => s.id === store.designId) ?? store.spacecraft[0] ?? null)
const a = computed(() => craft.value?.assembly ?? null)
const compiled = computed(() => craft.value?.compiled ?? null)
const b = computed(() => compiled.value?.budgets ?? null)
const usedBy = computed(() => (craft.value ? designUsers(craft.value.id) : []))
const readiness = computed(() => detailedPlanning(craft.value))
const tab = ref<"coverage" | "models">("coverage")
// A part change being previewed for this design: its projected budgets, and which line it touches.
const change = computed(() => (store.partChange && store.partChange.designId === craft.value?.id ? store.partChange : null))
const proj = computed(() => (change.value ? store.partPreview?.budgets ?? null : null))
const moved = (now: number | null | undefined, was: number | null) => now != null && was != null && Math.abs(now - was) > 1e-9
const pendingPart = computed(() => (change.value?.chosen ? componentById(change.value.chosen) : null))
watch(() => craft.value?.id, (id) => store.partChange && store.partChange.designId !== id && closePartChange())

const SUBSYSTEMS = computed<[string, string[]][]>(() =>
  [...new Set(store.componentKinds.map(k => k.group))].map(group => [group, store.componentKinds.filter(k => k.group === group).map(k => k.id)]))
const linesOf = (kinds: string[]) => (a.value?.parts ?? []).filter((l) => kinds.includes(componentById(l.component_id)?.kind ?? ""))
const value = (l: AssemblyPart, f: string) => componentById(l.component_id)?.values[f] ?? null
const lineMass = (l: AssemblyPart) => (value(l, "unit_mass_kg") ?? 0) * l.quantity
const groupMass = (kinds: string[]) => linesOf(kinds).reduce((s, l) => s + lineMass(l), 0)
const AXES: Record<string, number[]> = { "+X": [1, 0, 0], "−X": [-1, 0, 0], "+Y": [0, 1, 0], "−Y": [0, -1, 0], "+Z": [0, 0, 1], "−Z": [0, 0, -1] }
const axisName = (v?: number[]) => (v ? Object.entries(AXES).find(([, x]) => x.every((n, i) => Math.abs(n - v[i]) < 1e-9))?.[0] ?? `(${v.map((x) => fmtNum(x, 2)).join(", ")})` : "")
const placement = (l: AssemblyPart) =>
  l.placement ? Object.entries(l.placement).map(([k, v]) => `${k === "axis" ? "spin" : "faces"} ${axisName(v)}`).join(", ") : "—"
function rating(l: AssemblyPart) {
  const c = componentById(l.component_id)
  if (!c) return ""
  switch (c.kind) {
    case "battery": return `${fmtNum((value(l, "capacity_wh") ?? 0) * l.quantity)} Wh`
    case "solar_panel": {
      const p = (value(l, "area_m2") ?? 0) * (value(l, "efficiency") ?? 0) * 1361 * (a.value?.parameters.bus_efficiency?.value ?? 1)
      return `${fmtNum(p * l.quantity, 0)} W peak`
    }
    case "reaction_wheel": return `${fmtNum(value(l, "momentum_capacity_nms"), 3)} N·m·s`
    case "flat_mirror": return `${fmtNum(value(l, "mirror_area_m2"))} m²`
    case "imaging_camera": return `${fmtNum(value(l, "columns"), 0)} × ${fmtNum(value(l, "rows"), 0)} px`
  }
  return ""
}

const limit = computed(() => b.value?.targets?.mass_kg ?? null)
const massFrac = computed(() => (b.value && limit.value ? b.value.mass_kg / limit.value : null))
const margin = computed(() => (b.value?.solar_peak_w != null ? b.value.solar_peak_w - b.value.steady_load_w : null))
const shadowHours = computed(() => (b.value && b.value.steady_load_w > 0 ? b.value.battery_usable_wh / b.value.steady_load_w : null))
const meterClass = (frac: number | null) => (frac == null ? "" : frac > 1 ? "bad" : frac > 0.9 ? "warn" : "")
const pct = (frac: number | null) => `${Math.max(0, Math.min(1, frac ?? 0)) * 100}%`
const warnings = computed(() => (compiled.value?.issues ?? []).filter((i) => i.severity !== "info").length)

function modelSummary(m: { model: string; configuration: Record<string, unknown> }) {
  const c = m.configuration
  if (m.model === "battery") {
    const gen = c.generation as { kind: string; panels?: unknown[] }
    return `${fmtNum(c.capacity_wh as number)} Wh, reserve ${fmtNum(c.reserve_wh as number)} Wh, load ${fmtNum((c.phase_load_w as Record<string, number>).hold)} W · ${gen.kind === "solar_array" ? `${gen.panels?.length} panels` : "no generation"}`
  }
  if (m.model === "reaction_wheels") return `${(c.momentum_capacity_nms as number[]).length} wheels · ${(c.momentum_capacity_nms as number[]).map((x) => fmtNum(x, 3)).join(" / ")} N·m·s`
  if (m.model === "thermal") return `${fmtNum(c.heat_capacity_j_k as number)} J/K · ${fmtNum(c.minimum_temperature_k as number)}–${fmtNum(c.maximum_temperature_k as number)} K`
  return ""
}

const removeLine = (l: AssemblyPart) =>
  craft.value && openPartChange({ designId: craft.value.id, mode: "remove", lineId: l.id, kind: componentById(l.component_id)?.kind ?? "battery" })
const openSwap = (l: AssemblyPart) =>
  craft.value && openPartChange({ designId: craft.value.id, mode: "swap", lineId: l.id, kind: componentById(l.component_id)?.kind ?? "battery" })
const openAdd = (kind = "battery") => craft.value && openPartChange({ designId: craft.value.id, mode: "add", lineId: null, kind })
function openUser(id: string) {
  setWorkspace("missions")
  openStudyById(id)
}
const selectedLine = computed(() => (a.value?.parts.some((p) => p.id === store.designLine) ? store.designLine : null))
</script>

<template>
  <section class="ws" aria-label="Spacecraft">
    <aside class="side left">
      <div class="pane-head"><span class="pane-title">Designs</span><button class="tbtn icon" title="New design" @click="createDesign()">+</button></div>
      <div class="scroll">
        <nav class="tree">
          <button
            v-for="d in store.spacecraft"
            :key="d.id"
            :class="['titem', { sel: craft?.id === d.id }]"
            style="--d: 0"
            @click="(store.designId = d.id), (store.designLine = null)"
          >
            <span class="glyph">◇</span><span class="name">{{ d.name }}</span>
            <span class="meta">{{ d.assembly ? `${d.assembly.parts.reduce((n, l) => n + l.quantity, 0)} parts` : "fields" }}</span>
          </button>
        </nav>
      </div>
      <Splitter edge="left" />
    </aside>

    <div class="center">
      <template v-if="craft">
        <div class="ws-head">
          <h1>{{ craft.name }}</h1>
          <span :class="['ready-badge', readiness.ready ? 'ok' : 'warn']">{{ readiness.label }}</span>
          <span class="grow"></span>
          <template v-if="usedBy.length">
            <span class="sub">Used by</span>
            <button v-for="s in usedBy" :key="s.id" class="btn" :title="`Open ${s.name}`" @click="openUser(s.id)">{{ s.name }}</button>
          </template>
          <button v-else class="btn" @click="createMission(craft)">New mission from design</button>
          <button v-if="a" class="btn primary" @click="openAdd()">Add part…</button>
        </div>
        <div class="ws-body" @click.self="store.designLine = null">
          <div v-if="!a" class="cta">
            <h2>{{ craft.name }} is defined by fields</h2>
            <p>Its mass, mirror and energy budget are typed in directly. Build it from parts to get budgets, swaps and the battery, wheel and thermal models.</p>
            <div class="actions" style="justify-content: center"><button class="btn primary" @click="buildFromParts(craft.id)">Build from parts</button></div>
          </div>
          <template v-else-if="b">
            <div class="board">
              <div class="budget">
                <div class="k">Mass</div>
                <div class="big">{{ fmtNum(b.mass_kg, 1) }}<span v-if="proj && moved(proj.mass_kg, b.mass_kg)" class="proj"> → {{ fmtNum(proj.mass_kg, 1) }}</span> <small>{{ limit ? `of ${fmtNum(limit)} kg limit` : "kg" }}</small></div>
                <div :class="['meter', meterClass(proj && limit ? proj.mass_kg / limit : massFrac)]"><i :style="{ width: pct(proj && limit ? proj.mass_kg / limit : massFrac ?? 0) }"></i></div>
                <div class="detail">{{ limit ? `${fmtNum(limit - b.mass_kg, 1)} kg margin` : "Set a launch mass limit in the inspector" }} · structure {{ fmtNum(a.bus.structure_mass_kg) }} kg</div>
              </div>
              <div class="budget">
                <div class="k">Power</div>
                <div class="big">{{ fmtNum(b.solar_peak_w, 0) }}<span v-if="proj && moved(proj.solar_peak_w, b.solar_peak_w)" class="proj"> → {{ fmtNum(proj.solar_peak_w, 0) }}</span> <small>W solar peak</small></div>
                <div :class="['meter', margin != null && margin < 0 ? 'bad' : '']"><i :style="{ width: pct(b.solar_peak_w ? b.steady_load_w / b.solar_peak_w : 1) }"></i></div>
                <div class="detail">{{ fmtNum(b.steady_load_w, 1) }}<span v-if="proj && moved(proj.steady_load_w, b.steady_load_w)" class="proj"> → {{ fmtNum(proj.steady_load_w, 1) }}</span> W steady load · {{ margin == null ? 'Peak unavailable' : margin >= 0 ? `${fmtNum(margin, 0)} W spare in sunlight` : `${fmtNum(-margin, 0)} W short in sunlight` }}</div>
              </div>
              <div class="budget">
                <div class="k">Energy</div>
                <div class="big">{{ fmtNum(b.battery_usable_wh, 0) }}<span v-if="proj && moved(proj.battery_usable_wh, b.battery_usable_wh)" class="proj"> → {{ fmtNum(proj.battery_usable_wh, 0) }}</span> <small>Wh usable of {{ fmtNum(b.battery_capacity_wh, 0) }}</small></div>
                <div class="meter"><i :style="{ width: pct(b.battery_capacity_wh ? b.battery_usable_wh / b.battery_capacity_wh : 0) }"></i></div>
                <div class="detail">{{ shadowHours != null ? `Carries the steady load for ${fmtNum(shadowHours, 1)} h in shadow` : "No battery or no load" }}</div>
              </div>
              <div class="budget">
                <div class="k">Momentum</div>
                <div class="big">{{ b.wheel_count ? fmtNum(Math.min(...b.wheel_momentum_nms.map((x) => x ?? 0)), 3) : "—" }} <small>N·m·s per wheel</small></div>
                <div :class="['meter', (proj?.wheel_count ?? b.wheel_count) >= 3 ? '' : 'warn']"><i :style="{ width: pct((proj?.wheel_count ?? b.wheel_count) / 3) }"></i></div>
                <div class="detail">{{ b.wheel_count }}<span v-if="proj && moved(proj.wheel_count, b.wheel_count)" class="proj"> → {{ proj.wheel_count }}</span> wheel{{ (proj?.wheel_count ?? b.wheel_count) === 1 ? "" : "s" }}{{ b.wheel_count ? ` · ${linesOf(['reaction_wheel']).flatMap((l) => Array(l.quantity).fill(axisName(l.placement?.axis))).join(" ")}` : "" }}</div>
              </div>
            </div>
            <div class="bom">
              <template v-for="[group, kinds] in SUBSYSTEMS" :key="group">
                <h2>{{ group }}<span class="t">{{ fmtNum(groupMass(kinds), 2) }} kg</span></h2>
                <table>
                  <thead><tr><th>Part</th><th>Qty</th><th>Placement</th><th>Rating</th><th>Mass</th><th>Steady power</th><th></th></tr></thead>
                  <tbody>
                    <tr
                      v-for="l in linesOf(kinds)"
                      :key="l.id"
                      :class="{ sel: selectedLine === l.id, removing: change?.mode === 'remove' && change.lineId === l.id, swapping: change?.mode === 'swap' && change.lineId === l.id }"
                      @click="store.designLine = l.id"
                    >
                      <td class="strong">{{ componentById(l.component_id)?.name ?? "Missing part" }}<span v-if="change?.mode === 'swap' && change.lineId === l.id && pendingPart" class="pending-to"> → {{ pendingPart.name }}</span><span :class="['origin', { team: componentById(l.component_id)?.origin === 'team' }]">{{ componentById(l.component_id)?.origin === "team" ? "team" : "generic" }}</span></td>
                      <td class="mono">{{ l.quantity }}</td>
                      <td>{{ placement(l) }}</td>
                      <td class="mono">{{ rating(l) }}</td>
                      <td class="mono">{{ fmtNum(lineMass(l), 2) }} kg{{ value(l, "unit_mass_kg") == null ? " ?" : "" }}</td>
                      <td class="mono">{{ value(l, "steady_power_w") ? `${fmtNum((value(l, "steady_power_w") ?? 0) * l.quantity, 1)} W` : "—" }}</td>
                      <td @click.stop><div class="act"><button @click="openSwap(l)">Swap…</button><button :aria-label="`Remove ${componentById(l.component_id)?.name}`" @click="removeLine(l)">✕</button></div></td>
                    </tr>
                    <tr v-if="change?.mode === 'add' && pendingPart && kinds.includes(pendingPart.kind)" class="pending-add">
                      <td class="strong" colspan="7">＋ {{ pendingPart.name }} <span class="pending-note">pending · shown in the budgets above</span></td>
                    </tr>
                    <tr v-if="!linesOf(kinds).length && !(change?.mode === 'add' && pendingPart && kinds.includes(pendingPart.kind))" style="cursor: default">
                      <td colspan="7" style="color: var(--fg3)">No {{ group.toLowerCase() }} parts. <button class="btn" style="margin-left: 8px" @click="openAdd(kinds[0])">Add…</button></td>
                    </tr>
                  </tbody>
                </table>
              </template>
              <h2>Structure &amp; bus<span class="t">{{ fmtNum(a.bus.structure_mass_kg) }} kg</span></h2>
              <p class="note" style="margin: 4px 0 0 10px">Structure mass, moments of inertia, the thermal node and targets are in the inspector when no part is selected.</p>
            </div>
          </template>
        </div>
        <div class="bottom">
          <Splitter edge="bottom" />
          <div class="btabs">
            <button class="btab" :aria-selected="tab === 'coverage'" @click="tab = 'coverage'">Model coverage <span class="n">{{ warnings || "" }}</span></button>
            <button class="btab" :aria-selected="tab === 'models'" @click="tab = 'models'">Compiled models</button>
          </div>
          <div class="bbody">
            <div class="log" style="font-family: var(--font-ui); font-size: 12.5px; line-height: 1.6">
              <template v-if="!compiled"><div>Build the design from parts to see how it maps onto the library's models.</div></template>
              <template v-else-if="tab === 'coverage'">
                <div v-for="(i, n) in compiled.issues" :key="n" :style="{ color: i.severity === 'info' ? 'var(--fg2)' : 'var(--warn)' }">{{ i.severity === "info" ? "ⓘ" : "⚠" }} {{ i.message }}</div>
                <div v-if="!compiled.issues.length" style="color: var(--ok)">✓ Every part maps onto a library model.</div>
              </template>
              <template v-else>
                <div v-for="m in compiled.resource_models" :key="m.id"><span style="display: inline-block; width: 170px; color: var(--fg3)">{{ humanize(m.model) }}</span>{{ modelSummary(m) }}</div>
                <div v-for="model in Object.keys(compiled.payloads)" :key="model"><span style="display: inline-block; width: 170px; color: var(--fg3)">{{ humanize(model) }} payload</span>from catalog part</div>
                <div style="color: var(--fg3); margin-top: 6px">
                  {{ readiness.ready ? "Missions planned at detailed fidelity simulate these models with this design." : `Missions use these models only at detailed fidelity, which is blocked: ${readiness.reason}.` }}
                </div>
              </template>
            </div>
          </div>
        </div>
      </template>
      <div v-else class="cta"><h2>No designs yet</h2><p>Create one to start building from parts.</p><div class="actions" style="justify-content: center"><button class="btn primary" @click="createDesign()">New design</button></div></div>
    </div>

    <aside :class="['side', 'right', { 'with-parts': !!change }]">
      <Splitter edge="right" />
      <PartPanel v-if="change" :key="`${change.designId}:${change.mode}:${change.lineId}`" />
      <template v-else>
      <div class="pane-head"><span class="pane-title">Inspector</span></div>
      <div class="scroll">
        <div class="insp">
          <LineInspector v-if="craft && selectedLine" :key="selectedLine" :design-id="craft.id" :line-id="selectedLine" @swap="openSwap(a!.parts.find((p) => p.id === selectedLine)!)" />
          <DesignInspector v-else-if="craft" :id="craft.id" :key="craft.id" />
        </div>
      </div>
      </template>
    </aside>
  </section>
</template>
