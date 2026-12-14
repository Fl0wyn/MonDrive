// Données produites par MonDrive.ps1 (schéma 2).

export type Level = 'ok' | 'warn' | 'crit' | 'unknown'

export interface Health {
  level: Level
  label: string
  detail?: string
}

export interface AppInfo {
  name: string
  version: string
  repository: string
}

export interface UpdateInfo {
  current: string
  latest: string
  available: boolean
  url: string
}

export interface Thresholds {
  /** Ratio de remplissage (0-1) à partir duquel un volume est « à surveiller ». */
  warning: number
  /** Ratio de remplissage (0-1) à partir duquel un volume est critique. */
  critical: number
}

export interface Volume {
  /** Lettre de lecteur (Windows) ou point de montage (Linux). */
  name: string
  /** Nom du volume (Windows) ou périphérique (Linux). */
  label: string | null
  fileSystem: string | null
  sizeBytes: number
  freeBytes: number
  usedBytes: number
}

export type ServerStatus = 'ok' | 'error' | 'unreachable'

export interface Server {
  name: string
  host: string
  os: 'windows' | 'linux'
  user: string | null
  port: number | null
  status: ServerStatus
  message: string | null
  osCaption: string | null
  protocol: string | null
  durationMs: number
  volumes: Volume[]
}

export interface ConfigProblem {
  line: number
  message: string
}

export interface MonDriveReport {
  schema: 2
  app: AppInfo
  generatedAt: string
  computer: string
  account: string
  configPath: string
  thresholds: Thresholds
  durationMs: number
  warnings: string[]
  configErrors: ConfigProblem[]
  update: UpdateInfo | null
  servers: Server[]
}
