<script setup lang="ts">
import Icon from './Icon'

defineProps<{ message: string }>()
</script>

<template>
  <main class="container page">
    <div class="banner banner--crit" role="alert">
      <Icon name="x-circle" />
      <div>
        <p><strong>Impossible d'afficher le rapport</strong></p>
        <p>{{ message }}</p>
      </div>
    </div>
  </main>
</template>
