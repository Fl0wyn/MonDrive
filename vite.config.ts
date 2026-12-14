import { defineConfig } from 'vite'
import vue from '@vitejs/plugin-vue'
import { viteSingleFile } from 'vite-plugin-singlefile'

// Le rapport est un unique fichier HTML ouvert en file:// : tout (JS, CSS, icônes) est intégré,
// aucune requête réseau n'est faite à l'ouverture.
export default defineConfig({
  plugins: [vue(), viteSingleFile({ removeViteModuleLoader: true })],
  build: {
    // Edge / Chrome récents sur Windows Server 2016+ ; pas d'Internet Explorer.
    target: ['chrome109', 'edge109', 'firefox115', 'safari16'],
    outDir: 'dist/web',
    emptyOutDir: true,
    reportCompressedSize: false,
  },
})
