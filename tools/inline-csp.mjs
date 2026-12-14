// Après « vite build » : calcule l'empreinte SHA-256 de chaque <script> et <style> intégrés
// et ajoute une Content-Security-Policy stricte en tête du rapport.
// Le bloc de données <script type="application/json"> n'est jamais exécuté : il n'a pas d'empreinte.
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('..', import.meta.url))
const input = `${root}dist/web/index.html`
const output = `${root}dist/web/report.template.html`
const placeholder = '<script type="application/json" id="mon-data">__MON_DATA__</script>'

let html = readFileSync(input, 'utf8')

const count = html.split(placeholder).length - 1
if (count !== 1) throw new Error(`Emplacement des données trouvé ${count} fois (1 attendu)`)
if (/<script[^>]+\bsrc=|<link[^>]+rel="?stylesheet/i.test(html)) {
  throw new Error('Ressource externe détectée : le rapport doit être entièrement autonome')
}

const sha256 = (text) => `'sha256-${createHash('sha256').update(text, 'utf8').digest('base64')}'`
const hashes = (regex) => [...html.matchAll(regex)].map((m) => sha256(m[1]))

const scriptHashes = hashes(/<script(?![^>]*type="application\/json")[^>]*>([\s\S]*?)<\/script>/gi)
const styleHashes = hashes(/<style[^>]*>([\s\S]*?)<\/style>/gi)
if (scriptHashes.length === 0) throw new Error('Aucun script intégré trouvé')

const policy = [
  "default-src 'none'",
  `script-src ${scriptHashes.join(' ')}`,
  `style-src ${styleHashes.join(' ') || "'none'"}`,
  'img-src data:',
  "font-src 'none'",
  "connect-src 'none'",
  "object-src 'none'",
  "base-uri 'none'",
  "form-action 'none'",
  "require-trusted-types-for 'script'",
  'trusted-types vue',
].join('; ')

html = html.replace(/<head>/i, `<head>\n    <meta http-equiv="Content-Security-Policy" content="${policy}">`)
writeFileSync(output, html, 'utf8')
console.log(`CSP ajoutée : ${scriptHashes.length} script(s), ${styleHashes.length} style(s) -> ${output}`)
