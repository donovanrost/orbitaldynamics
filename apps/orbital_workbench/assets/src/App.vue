<script setup lang="ts">
import { onMounted, onUnmounted, watch } from "vue"
import { boot, store } from "./store"
import { handleKey } from "./commands"
import { readPalette } from "./draw/canvas"
import IconSprite from "./components/IconSprite.vue"
import Toolbar from "./components/Toolbar.vue"
import Explorer from "./components/Explorer.vue"
import Viewport from "./components/Viewport.vue"
import BottomPanel from "./components/BottomPanel.vue"
import Inspector from "./components/Inspector.vue"
import StatusBar from "./components/StatusBar.vue"
import CommandPalette from "./components/CommandPalette.vue"
import ContextMenu from "./components/ContextMenu.vue"
import Toasts from "./components/Toasts.vue"
import Splitter from "./components/Splitter.vue"
import WorkspaceRail from "./components/WorkspaceRail.vue"
import CatalogWorkspace from "./components/CatalogWorkspace.vue"
import SpacecraftWorkspace from "./components/SpacecraftWorkspace.vue"

const systemDark = window.matchMedia("(prefers-color-scheme: dark)")
const applyTheme = () => {
  if (store.theme === "system") document.documentElement.removeAttribute("data-theme")
  else document.documentElement.setAttribute("data-theme", store.theme)
  readPalette()
}
watch(() => store.theme, applyTheme)

onMounted(() => {
  applyTheme()
  systemDark.addEventListener("change", readPalette)
  document.fonts?.ready.then(readPalette)
  window.addEventListener("keydown", handleKey)
  boot()
})
onUnmounted(() => window.removeEventListener("keydown", handleKey))
</script>

<template>
  <IconSprite />
  <div v-if="store.bootError" class="boot">
    <div>
      <h1>The workbench couldn't load</h1>
      <p>{{ store.bootError }}</p>
    </div>
  </div>
  <div
    v-else
    class="app"
    :style="{ '--lw': `${store.sizes.left}px`, '--rw': `${store.sizes.right}px`, '--bh': `${store.sizes.bottom}px` }"
  >
    <Toolbar />
    <WorkspaceRail />
    <CatalogWorkspace v-if="store.workspace === 'catalog'" />
    <SpacecraftWorkspace v-else-if="store.workspace === 'spacecraft'" />
    <div v-show="store.workspace === 'missions'" class="work" id="work">
      <aside v-show="store.panels.left" class="side left" aria-label="Explorer">
        <Explorer />
        <Splitter edge="left" />
      </aside>
      <div class="center">
        <Viewport />
        <div v-show="store.panels.bottom" class="bottom">
          <Splitter edge="bottom" />
          <BottomPanel />
        </div>
      </div>
      <aside v-show="store.panels.right" class="side right" aria-label="Inspector">
        <Splitter edge="right" />
        <Inspector />
      </aside>
    </div>
    <StatusBar />
  </div>
  <CommandPalette v-if="store.palette" />
  <ContextMenu v-if="store.menu" />
  <Toasts />
</template>
