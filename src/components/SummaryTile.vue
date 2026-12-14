<script setup lang="ts">
import type { Health } from '../types'
import StatusPill from './StatusPill.vue'

defineProps<{ title: string; health: Health }>()
</script>

<template>
  <article class="tile" :class="`tile--${health.level}`">
    <h2 class="tile__title">{{ title }}</h2>
    <div class="tile__value">{{ health.label }}</div>
    <div><StatusPill :level="health.level" /></div>
    <p v-if="health.detail" class="tile__detail">{{ health.detail }}</p>
  </article>
</template>
