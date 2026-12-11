import { defineConfig } from 'vite';
import { svelte } from '@sveltejs/vite-plugin-svelte';

// Output is embedded in the controller binary. No CDN, no runtime downloads.
export default defineConfig({
  plugins: [svelte()],
  build: {
    outDir: '../src/ui2',
    emptyOutDir: true,
    assetsInlineLimit: 0,
    cssCodeSplit: false,
    modulePreload: false,
    rollupOptions: {
      output: {
        entryFileNames: 'app.js',
        chunkFileNames: 'app.js',
        assetFileNames: 'style.css',
      },
    },
  },
});
