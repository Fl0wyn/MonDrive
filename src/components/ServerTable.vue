<script setup lang="ts">
import { computed, onBeforeUnmount, ref, useId, watch } from 'vue'
import type { Server, Thresholds } from '../types'
import { maxUsage, serverState, stateDisplay, stateRank, type ServerState } from '../lib/health'
import { formatNumber, formatPercent, plural } from '../lib/format'
import Icon from './Icon'
import StatusPill from './StatusPill.vue'
import UsageMeter from './UsageMeter.vue'

const props = defineProps<{ servers: Server[]; thresholds: Thresholds }>()

type SortKey = 'name' | 'state' | 'usage'
type Direction = 'ascending' | 'descending'

const columns: Record<SortKey, string> = { name: 'Serveur', state: 'État', usage: 'Remplissage max.' }

// Par défaut : les problèmes d'abord (état le plus grave, puis volume le plus plein).
const sortKey = ref<SortKey>('state')
const direction = ref<Direction>('descending')
const query = ref('')
const problemsOnly = ref(false)
const announcement = ref('')
const captionId = useId()
const searchId = useId()

interface Row {
  key: string
  server: Server
  state: ServerState
  max: number
}

const collator = new Intl.Collator('fr', { numeric: true, sensitivity: 'base' })

const rows = computed<Row[]>(() =>
  props.servers.map((server) => ({
    key: `${server.os}|${server.host}|${server.port ?? ''}`,
    server,
    state: serverState(server, props.thresholds),
    max: maxUsage(server),
  })),
)

function normalize(text: string): string {
  return text.normalize('NFD').replace(/\p{Diacritic}/gu, '').toLowerCase()
}

function compare(a: Row, b: Row): number {
  switch (sortKey.value) {
    case 'name':
      return collator.compare(a.server.name, b.server.name)
    case 'usage':
      return a.max - b.max
    case 'state':
      return stateRank[a.state] - stateRank[b.state] || a.max - b.max
  }
}

const visibleRows = computed(() => {
  const needle = normalize(query.value.trim())
  const filtered = rows.value.filter((row) => {
    if (problemsOnly.value && row.state === 'ok') return false
    if (!needle) return true
    const haystack = [row.server.name, row.server.host, row.server.user, row.server.osCaption, row.server.os]
    return normalize(haystack.filter(Boolean).join(' ')).includes(needle)
  })
  const factor = direction.value === 'ascending' ? 1 : -1
  // Tri stable : les lignes égales gardent l'ordre de la liste des serveurs.
  return filtered.sort((a, b) => factor * compare(a, b))
})

const isFiltered = computed(() => problemsOnly.value || query.value.trim() !== '')

function ariaSort(key: SortKey): Direction | undefined {
  return sortKey.value === key ? direction.value : undefined
}

function sortBy(key: SortKey) {
  if (sortKey.value === key) {
    direction.value = direction.value === 'ascending' ? 'descending' : 'ascending'
  } else {
    sortKey.value = key
    direction.value = 'ascending'
  }
  // Une seule annonce par tri ; le focus reste sur le bouton d'en-tête.
  const order = direction.value === 'ascending' ? 'ordre croissant' : 'ordre décroissant'
  announcement.value = `Trié par ${columns[key]}, ${order}, ${plural(visibleRows.value.length, 'serveur')}`
}

// Annonce du nombre de résultats une fois la saisie terminée (pas à chaque touche).
let timer: ReturnType<typeof setTimeout> | undefined
watch([query, problemsOnly], () => {
  clearTimeout(timer)
  timer = setTimeout(() => {
    announcement.value = `${plural(visibleRows.value.length, 'serveur')} affiché${visibleRows.value.length >= 2 ? 's' : ''} sur ${props.servers.length}`
  }, 500)
})
onBeforeUnmount(() => clearTimeout(timer))

function osLabel(server: Server): string {
  if (server.osCaption) return server.osCaption
  return server.os === 'windows' ? 'Windows' : 'Linux'
}

function connection(server: Server): string {
  if (server.os === 'linux') return `${server.user ?? '?'}@${server.host}${server.port && server.port !== 22 ? `:${server.port}` : ''}`
  return server.host !== server.name ? server.host : ''
}
</script>

<template>
  <section class="card span-all">
    <div class="toolbar no-print">
      <div class="field">
        <label :for="searchId">Rechercher un serveur</label>
        <input
          :id="searchId"
          v-model="query"
          type="search"
          autocomplete="off"
          spellcheck="false"
          placeholder="Nom, adresse, système…"
        />
      </div>
      <label class="check">
        <input v-model="problemsOnly" type="checkbox" />
        Problèmes uniquement
      </label>
    </div>

    <p class="visually-hidden" role="status">{{ announcement }}</p>

    <div class="server-table-wrap" role="region" :aria-labelledby="captionId" tabindex="0">
      <table class="table server-table">
        <caption :id="captionId">
          Serveurs
          <span class="muted">
            ({{ isFiltered ? `${visibleRows.length} sur ${servers.length}, filtre actif` : servers.length }})
          </span>
        </caption>
        <thead>
          <tr>
            <th scope="col" class="sortable col-name" :aria-sort="ariaSort('name')">
              <button type="button" class="sort-button" aria-description="Triable" @click="sortBy('name')">
                {{ columns.name }}<Icon name="arrow-up" class="sort-icon" />
              </button>
              <span class="print-label">{{ columns.name }}</span>
            </th>
            <th scope="col" class="col-os">Système</th>
            <th scope="col" class="sortable col-state" :aria-sort="ariaSort('state')">
              <button type="button" class="sort-button" aria-description="Triable" @click="sortBy('state')">
                {{ columns.state }}<Icon name="arrow-up" class="sort-icon" />
              </button>
              <span class="print-label">{{ columns.state }}</span>
            </th>
            <th scope="col">Volumes</th>
            <th scope="col" class="sortable num col-max" :aria-sort="ariaSort('usage')">
              <button type="button" class="sort-button" aria-description="Triable" @click="sortBy('usage')">
                {{ columns.usage }}<Icon name="arrow-up" class="sort-icon" />
              </button>
              <span class="print-label">{{ columns.usage }}</span>
            </th>
          </tr>
        </thead>
        <tbody>
          <!-- Lignes à clé : un tri déplace les <tr> existants, il ne les recrée pas. -->
          <tr v-for="row in visibleRows" :key="row.key">
            <th scope="row">
              <span class="server-name">
                {{ row.server.name }}
                <small v-if="connection(row.server)" class="mono">{{ connection(row.server) }}</small>
              </span>
            </th>
            <td data-label="Système">
              <span class="server-os">
                <span class="server-os__name">
                  <Icon :name="row.server.os === 'windows' ? 'windows' : 'terminal'" /><span>{{ osLabel(row.server) }}</span>
                </span>
                <small v-if="row.server.protocol">via {{ row.server.protocol }} · {{ formatNumber(row.server.durationMs / 1000) }} s</small>
              </span>
            </td>
            <td data-label="État">
              <span class="server-state">
                <StatusPill :level="stateDisplay[row.state].level" :label="stateDisplay[row.state].label" />
                <small v-if="row.server.message">{{ row.server.message }}</small>
              </span>
            </td>
            <td data-label="Volumes">
              <div v-if="row.server.volumes.length" class="server-volumes">
                <UsageMeter
                  v-for="volume in row.server.volumes"
                  :key="volume.name"
                  :name="volume.name"
                  :detail="volume.label || undefined"
                  :used-bytes="volume.usedBytes"
                  :free-bytes="volume.freeBytes"
                  :thresholds="thresholds"
                />
              </div>
              <span v-else class="muted">—</span>
            </td>
            <td data-label="Remplissage max." class="num">
              <span v-if="row.max >= 0" :class="`text-${stateDisplay[row.state].level}`">{{ formatPercent(row.max) }}</span>
              <span v-else class="muted">—</span>
            </td>
          </tr>
          <tr v-if="visibleRows.length === 0" class="empty-row">
            <td colspan="5">
              {{ servers.length === 0 ? 'Aucun serveur dans la liste.' : 'Aucun serveur ne correspond au filtre.' }}
            </td>
          </tr>
        </tbody>
      </table>
    </div>
  </section>
</template>
