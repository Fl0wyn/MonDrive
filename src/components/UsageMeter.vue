<script setup lang="ts">
import { computed, useId } from 'vue'
import type { Thresholds } from '../types'
import { DEFAULT_THRESHOLDS, usageLevel, usageRatio } from '../lib/health'
import { formatBytes, formatPercent } from '../lib/format'

const props = withDefaults(
  defineProps<{ name: string; detail?: string; usedBytes: number; freeBytes: number; thresholds?: Thresholds }>(),
  { detail: undefined, thresholds: () => DEFAULT_THRESHOLDS },
)

const labelId = useId()
const ratio = computed(() => usageRatio(props))
const level = computed(() => usageLevel(ratio.value, props.thresholds))
</script>

<template>
  <div class="usage">
    <div class="usage__head">
      <span :id="labelId" class="usage__name">
        {{ name }} <span v-if="detail" class="muted">{{ detail }}</span>
      </span>
      <span class="usage__percent" :class="`text-${level}`">{{ formatPercent(ratio) }}</span>
    </div>
    <meter
      class="meter"
      :class="`meter--${level}`"
      :aria-labelledby="labelId"
      min="0"
      max="1"
      :low="thresholds.warning"
      :high="thresholds.critical"
      optimum="0"
      :value="ratio"
    ></meter>
    <div class="usage__foot">
      {{ formatBytes(freeBytes) }} libres sur {{ formatBytes(usedBytes + freeBytes) }}
    </div>
  </div>
</template>
