import { createApp } from 'vue'
import App from './App.vue'
import ErrorView from './components/ErrorView.vue'
import { loadReport } from './lib/report'
import type { MonDriveReport } from './types'
import './styles/main.css'

const SCHEMA = 2

loadReport<MonDriveReport>(SCHEMA)
  .then((report) => {
    // Le titre sert de nom de fichier proposé lors de l'enregistrement en PDF.
    document.title = `MonDrive_${report.generatedAt.slice(0, 10)}`
    createApp(App, { report }).mount('#app')
  })
  .catch((error: unknown) => {
    createApp(ErrorView, { message: error instanceof Error ? error.message : String(error) }).mount('#app')
  })
