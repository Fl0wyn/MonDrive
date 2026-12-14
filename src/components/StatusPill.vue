<script setup lang="ts">
import type { Level } from '../types'
import { levelText } from '../lib/health'
import Icon from './Icon'

defineProps<{ level: Level; label?: string }>()

const icons = { ok: 'check-circle', warn: 'alert', crit: 'x-circle', unknown: 'help-circle' } as const
</script>

<template>
  <span class="pill" :class="`pill--${level}`"><Icon :name="icons[level]" />{{ label ?? levelText[level] }}</span>
</template>
