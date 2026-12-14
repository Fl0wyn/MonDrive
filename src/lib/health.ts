// Règles d'évaluation des serveurs et des volumes.
import type { Health, Level, MonDriveReport, Server, Thresholds, Volume } from '../types'
import { formatPercent, plural } from './format'

export const DEFAULT_THRESHOLDS: Thresholds = { warning: 0.8, critical: 0.9 }

export const levelText: Record<Level, string> = {
  ok: 'OK',
  warn: 'Attention',
  crit: 'Critique',
  unknown: 'Inconnu',
}

export function usageRatio(volume: Pick<Volume, 'usedBytes' | 'freeBytes'>): number {
  const total = volume.usedBytes + volume.freeBytes
  return total > 0 ? volume.usedBytes / total : 0
}

export function usageLevel(ratio: number, thresholds: Thresholds = DEFAULT_THRESHOLDS): Level {
  if (ratio >= thresholds.critical) return 'crit'
  if (ratio >= thresholds.warning) return 'warn'
  return 'ok'
}

/** Remplissage du volume le plus plein, ou -1 si aucun volume n'est connu. */
export function maxUsage(server: Server): number {
  return server.volumes.reduce((max, volume) => Math.max(max, usageRatio(volume)), -1)
}

export type ServerState = 'ok' | 'warn' | 'crit' | 'error' | 'unreachable'

export function serverState(server: Server, thresholds: Thresholds): ServerState {
  if (server.status === 'unreachable') return 'unreachable'
  if (server.status === 'error') return 'error'
  const max = maxUsage(server)
  if (max < 0) return 'ok'
  const level = usageLevel(max, thresholds)
  return level === 'crit' ? 'crit' : level === 'warn' ? 'warn' : 'ok'
}

/** Gravité croissante : sert au tri par état. */
export const stateRank: Record<ServerState, number> = { ok: 0, warn: 1, crit: 2, error: 3, unreachable: 4 }

export const stateDisplay: Record<ServerState, { level: Level; label: string }> = {
  ok: { level: 'ok', label: 'OK' },
  warn: { level: 'warn', label: 'À surveiller' },
  crit: { level: 'crit', label: 'Critique' },
  error: { level: 'warn', label: 'Erreur' },
  unreachable: { level: 'crit', label: 'Injoignable' },
}

interface VolumeRef {
  server: Server
  volume: Volume
  ratio: number
}

function allVolumes(report: MonDriveReport): VolumeRef[] {
  return report.servers.flatMap((server) =>
    server.volumes.map((volume) => ({ server, volume, ratio: usageRatio(volume) })),
  )
}

function describe(ref: VolumeRef): string {
  return `${ref.server.name} ${ref.volume.name} : ${formatPercent(ref.ratio)}`
}

export function serversHealth(report: MonDriveReport): Health {
  const total = report.servers.length
  if (total === 0) return { level: 'unknown', label: 'Aucun serveur', detail: 'La liste des serveurs est vide.' }
  const answered = report.servers.filter((s) => s.status === 'ok').length
  return {
    level: answered === total ? 'ok' : 'warn',
    label: `${answered} / ${plural(total, 'serveur')}`,
    detail: answered === total ? 'Tous les serveurs ont répondu.' : `${total - answered} sans réponse exploitable.`,
  }
}

export function failuresHealth(report: MonDriveReport): Health {
  const unreachable = report.servers.filter((s) => s.status === 'unreachable')
  const errors = report.servers.filter((s) => s.status === 'error')
  const count = unreachable.length + errors.length
  if (count === 0) return { level: 'ok', label: 'Aucun', detail: 'Tous les serveurs sont joignables.' }
  const names = [...unreachable, ...errors].map((s) => s.name)
  return {
    level: unreachable.length > 0 ? 'crit' : 'warn',
    label: plural(count, 'serveur'),
    detail: names.length > 3 ? `${names.slice(0, 3).join(', ')}…` : names.join(', '),
  }
}

export function criticalVolumesHealth(report: MonDriveReport): Health {
  const critical = allVolumes(report)
    .filter((ref) => ref.ratio >= report.thresholds.critical)
    .sort((a, b) => b.ratio - a.ratio)
  if (critical.length === 0) {
    return { level: 'ok', label: 'Aucun', detail: `Aucun volume rempli à ${formatPercent(report.thresholds.critical)} ou plus.` }
  }
  return { level: 'crit', label: plural(critical.length, 'volume'), detail: describe(critical[0]!) }
}

export function warningVolumesHealth(report: MonDriveReport): Health {
  const warning = allVolumes(report)
    .filter((ref) => ref.ratio >= report.thresholds.warning && ref.ratio < report.thresholds.critical)
    .sort((a, b) => b.ratio - a.ratio)
  if (warning.length === 0) {
    return { level: 'ok', label: 'Aucun', detail: `Aucun volume entre ${formatPercent(report.thresholds.warning)} et ${formatPercent(report.thresholds.critical)}.` }
  }
  return { level: 'warn', label: plural(warning.length, 'volume'), detail: describe(warning[0]!) }
}
