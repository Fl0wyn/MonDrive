// Formatage fr-FR basé sur Intl (aucune dépendance type luxon).

const LOCALE = 'fr-FR'

const number1 = new Intl.NumberFormat(LOCALE, { maximumFractionDigits: 1 })
const percent0 = new Intl.NumberFormat(LOCALE, { style: 'percent', maximumFractionDigits: 0 })
const dateTime = new Intl.DateTimeFormat(LOCALE, { dateStyle: 'medium', timeStyle: 'short' })
const dateOnly = new Intl.DateTimeFormat(LOCALE, { dateStyle: 'medium' })
const fullDate = new Intl.DateTimeFormat(LOCALE, { dateStyle: 'full', timeStyle: 'short' })
const relative = new Intl.RelativeTimeFormat('fr', { numeric: 'auto' })

const BYTE_UNITS = ['o', 'Ko', 'Mo', 'Go', 'To', 'Po']

/** Taille en unités binaires (1 Go = 1024³ octets), comme l'Explorateur Windows. */
export function formatBytes(bytes: number | null | undefined): string {
  if (bytes == null || !Number.isFinite(bytes) || bytes < 0) return '—'
  if (bytes === 0) return '0 o'
  const exponent = Math.min(Math.floor(Math.log(bytes) / Math.log(1024)), BYTE_UNITS.length - 1)
  return `${number1.format(bytes / 1024 ** exponent)} ${BYTE_UNITS[exponent]}`
}

export function formatPercent(ratio: number): string {
  return percent0.format(Number.isFinite(ratio) ? ratio : 0)
}

export function formatNumber(value: number): string {
  return number1.format(value)
}

export function formatBitrate(bitsPerSecond: number | null | undefined): string {
  if (bitsPerSecond == null || !Number.isFinite(bitsPerSecond)) return '—'
  if (bitsPerSecond >= 1e9) return `${number1.format(bitsPerSecond / 1e9)} Gbit/s`
  return `${number1.format(bitsPerSecond / 1e6)} Mbit/s`
}

export function parseDate(iso: string | null | undefined): Date | null {
  if (!iso) return null
  const date = new Date(iso)
  return Number.isNaN(date.getTime()) ? null : date
}

export function formatDateTime(iso: string | null | undefined): string {
  const date = parseDate(iso)
  return date ? dateTime.format(date) : '—'
}

export function formatDate(iso: string | null | undefined): string {
  const date = parseDate(iso)
  return date ? dateOnly.format(date) : '—'
}

export function formatFullDate(iso: string | null | undefined): string {
  const date = parseDate(iso)
  if (!date) return '—'
  const text = fullDate.format(date)
  return text.charAt(0).toUpperCase() + text.slice(1)
}

/** Âge en jours entre une date et la date de référence (date du rapport, pas l'heure de lecture). */
export function ageInDays(iso: string | null | undefined, reference: Date): number | null {
  const date = parseDate(iso)
  if (!date) return null
  return (reference.getTime() - date.getTime()) / 86_400_000
}

/** « il y a 3 jours », relatif à la date de génération du rapport. */
export function formatRelative(iso: string | null | undefined, reference: Date): string {
  const date = parseDate(iso)
  if (!date) return ''
  const seconds = (date.getTime() - reference.getTime()) / 1000
  const abs = Math.abs(seconds)
  if (abs < 60) return relative.format(Math.round(seconds), 'second')
  if (abs < 3600) return relative.format(Math.round(seconds / 60), 'minute')
  if (abs < 86_400) return relative.format(Math.round(seconds / 3600), 'hour')
  if (abs < 86_400 * 45) return relative.format(Math.round(seconds / 86_400), 'day')
  if (abs < 86_400 * 365) return relative.format(Math.round(seconds / (86_400 * 30)), 'month')
  return relative.format(Math.round(seconds / (86_400 * 365)), 'year')
}

export function formatDuration(totalSeconds: number): string {
  if (!Number.isFinite(totalSeconds) || totalSeconds < 0) return '—'
  const days = Math.floor(totalSeconds / 86_400)
  const hours = Math.floor((totalSeconds % 86_400) / 3600)
  const minutes = Math.floor((totalSeconds % 3600) / 60)
  if (days > 0) return `${days} j ${hours} h`
  if (hours > 0) return `${hours} h ${minutes} min`
  return `${minutes} min`
}

/** « 0 incident », « 1 incident », « 3 incidents » (règle française : pluriel à partir de 2). */
export function plural(count: number, singular: string, pluralForm = `${singular}s`): string {
  return `${count} ${count >= 2 ? pluralForm : singular}`
}

/** Numéro de semaine ISO 8601. */
export function isoWeek(date: Date): number {
  const target = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()))
  const day = target.getUTCDay() || 7
  target.setUTCDate(target.getUTCDate() + 4 - day)
  const yearStart = new Date(Date.UTC(target.getUTCFullYear(), 0, 1))
  return Math.ceil(((target.getTime() - yearStart.getTime()) / 86_400_000 + 1) / 7)
}
