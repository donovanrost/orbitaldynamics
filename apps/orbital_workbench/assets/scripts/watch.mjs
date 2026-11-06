// Phoenix runs this as a dev watcher. Vite's own --watch outlives the server,
// so stop when Phoenix closes our stdin.
import { build } from "vite"

const watcher = await build({ mode: "development", build: { watch: {} } })
process.stdin.on("close", async () => {
  await watcher.close?.()
  process.exit(0)
})
process.stdin.resume()
