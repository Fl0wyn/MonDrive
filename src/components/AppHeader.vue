<script setup lang="ts">
import { computed } from 'vue'
import { formatFullDate, isoWeek, parseDate } from '../lib/format'
import Icon from './Icon'

const props = defineProps<{
  appName: string
  version: string
  title: string
  generatedAt: string
  color: string
}>()

const week = computed(() => {
  const date = parseDate(props.generatedAt)
  return date ? isoWeek(date) : null
})

function print() {
  window.print()
}
</script>

<template>
  <header class="app-header">
    <div class="container app-header__inner">
      <div class="brand">
        <svg class="brand__logo" viewBox="0 0 512 512" aria-hidden="true" focusable="false">
          <rect width="512" height="512" rx="88.57" :fill="color" />
          <g fill="#fff">
            <rect x="104.83" y="276.88" width="130.29" height="130.29" rx="22.54" />
            <rect x="276.88" y="276.88" width="130.29" height="130.29" rx="22.54" />
            <rect x="104.83" y="104.83" width="130.29" height="130.29" rx="22.54" />
          </g>
        </svg>
        <div>
          <div class="brand__name">{{ appName }}</div>
          <div class="brand__version">v{{ version }}</div>
        </div>
      </div>
      <div class="app-header__title">
        <h1>{{ title }}</h1>
        <p class="muted">
          {{ formatFullDate(generatedAt) }}<template v-if="week"> · semaine {{ week }}</template>
        </p>
      </div>
      <div class="app-header__actions no-print">
        <button type="button" class="button button--primary" @click="print">
          <Icon name="printer" />Imprimer / PDF
        </button>
      </div>
    </div>
  </header>
</template>
