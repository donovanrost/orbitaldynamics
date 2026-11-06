import { defineConfig } from "vite"
import vue from "@vitejs/plugin-vue"

// Builds the client straight into Phoenix's static directory with stable names,
// so the page template can reference /assets/app.js and /assets/app.css.
export default defineConfig(({ mode }) => ({
  plugins: [vue()],
  publicDir: false,
  build: {
    outDir: "../priv/static/assets",
    emptyOutDir: true,
    target: "es2022",
    sourcemap: mode === "development",
    minify: mode !== "development",
    rollupOptions: {
      input: { app: "src/main.ts" },
      output: {
        entryFileNames: "[name].js",
        chunkFileNames: "[name].js",
        assetFileNames: "[name][extname]",
      },
    },
  },
}))
