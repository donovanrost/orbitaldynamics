<script setup lang="ts">
import Icon from "./Icon.vue"
import { store, dismissToast } from "../store"
</script>

<template>
  <div class="toasts" aria-live="polite">
    <div v-for="t in store.toasts" :key="t.id" :class="['toast', t.tone]" role="status">
      <span>{{ t.message }}</span>
      <button v-if="t.action" class="btn" @click="t.action.run(), dismissToast(t.id)">{{ t.action.label }}</button>
      <button class="x" aria-label="Dismiss" @click="dismissToast(t.id)"><Icon name="x" /></button>
    </div>
  </div>
</template>
