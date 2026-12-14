// Lit les données injectées par PowerShell dans <script type="application/json" id="mon-data">.
// Les données ne sont jamais interprétées comme du HTML : Vue n'utilise que l'interpolation de texte.

export class ReportLoadError extends Error {}

export async function loadReport<T extends { schema: number }>(expectedSchema: number): Promise<T> {
  const text = document.getElementById('mon-data')?.textContent?.trim() ?? ''

  if (!text.startsWith('{')) {
    if (import.meta.env.DEV) {
      // En développement (npm run dev), on affiche le jeu de données d'exemple.
      const sample = await import('../../sample/data.json')
      return sample.default as unknown as T
    }
    throw new ReportLoadError(
      "Ce fichier est le modèle du rapport et ne contient aucune donnée : lancez le script PowerShell pour générer un rapport.",
    )
  }

  let data: T
  try {
    data = JSON.parse(text) as T
  } catch {
    throw new ReportLoadError('Les données du rapport sont illisibles (JSON invalide).')
  }
  if (data.schema !== expectedSchema) {
    throw new ReportLoadError(
      `Version de données inattendue (${String(data.schema)}, attendu ${expectedSchema}). Mettez à jour l'application.`,
    )
  }
  return data
}
