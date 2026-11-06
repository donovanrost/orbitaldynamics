<script setup lang="ts">
withDefaults(defineProps<{ title: string; aside?: string | number; open?: boolean }>(), { open: true, aside: "" })
</script>

<template>
  <details class="sect" :open="open">
    <summary><svg class="i chev" aria-hidden="true"><use href="#i-chev" /></svg>{{ title }}<span class="aside">{{ aside }}</span></summary>
    <slot />
  </details>
</template>
