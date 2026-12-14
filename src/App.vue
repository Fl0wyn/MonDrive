<script setup lang="ts">
import { computed } from 'vue'
import type { MonDriveReport } from './types'
import { criticalVolumesHealth, failuresHealth, serversHealth, warningVolumesHealth } from './lib/health'
import { formatNumber, formatPercent, plural } from './lib/format'
import AppHeader from './components/AppHeader.vue'
import Icon from './components/Icon'
import ServerTable from './components/ServerTable.vue'
import SummaryTile from './components/SummaryTile.vue'

const props = defineProps<{ report: MonDriveReport }>()

const tiles = computed(() => [
  { title: 'Serveurs interrogés', health: serversHealth(props.report) },
  { title: 'Injoignables ou en erreur', health: failuresHealth(props.report) },
  { title: `Volumes ≥ ${formatPercent(props.report.thresholds.critical)}`, health: criticalVolumesHealth(props.report) },
  { title: 'Volumes à surveiller', health: warningVolumesHealth(props.report) },
])
</script>

<template>
  <AppHeader
    :app-name="report.app.name"
    :version="report.app.version"
    title="État des disques"
    :generated-at="report.generatedAt"
    color="#4caf50"
  />

  <main class="container page">
    <div v-if="report.update?.available" class="banner banner--info no-print">
      <Icon name="download" />
      <div>
        <p>
          <strong>MonDrive v{{ report.update.latest }} est disponible</strong> (version installée : v{{ report.update.current }}).
        </p>
        <p class="muted">
          Pour mettre à jour, exécutez <code>MonDrive.ps1 -Update</code> : la version publiée est téléchargée puis vérifiée (SHA-256) avant installation.
        </p>
      </div>
    </div>

    <div v-for="(warning, index) in report.warnings" :key="index" class="banner banner--warn" role="note">
      <Icon name="alert" />
      <p>{{ warning }}</p>
    </div>

    <div v-if="report.configErrors.length" class="banner banner--warn" role="note">
      <Icon name="list" />
      <div>
        <p>
          <strong>Liste des serveurs : {{ plural(report.configErrors.length, 'ligne') }} à corriger</strong>
          <span class="muted"> ({{ report.configPath }})</span>
        </p>
        <ul class="config-errors">
          <li v-for="problem in report.configErrors" :key="problem.line">Ligne {{ problem.line }} : {{ problem.message }}</li>
        </ul>
        <p class="muted no-print">Pour la modifier : <code>MonDrive.ps1 -EditConfig</code></p>
      </div>
    </div>

    <section class="tiles" aria-label="Synthèse">
      <SummaryTile v-for="tile in tiles" :key="tile.title" :title="tile.title" :health="tile.health" />
    </section>

    <ServerTable :servers="report.servers" :thresholds="report.thresholds" />

    <footer class="app-footer">
      Rapport généré par {{ report.app.name }} v{{ report.app.version }} depuis {{ report.computer }}
      ({{ report.account }}) en {{ formatNumber(report.durationMs / 1000) }} s
      · seuils {{ formatPercent(report.thresholds.warning) }} / {{ formatPercent(report.thresholds.critical) }}
      · <a :href="report.app.repository" rel="noopener noreferrer" target="_blank">{{ report.app.repository.replace('https://', '') }}</a>
    </footer>
  </main>
</template>
