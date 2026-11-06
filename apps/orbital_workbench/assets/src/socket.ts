import { Socket } from "phoenix"
import type { RunSummary } from "./types"

/** Joins the run progress channel. Returns a function that reports connection changes. */
export function connectRuns(onUpdate: (run: RunSummary) => void, onConnection: (connected: boolean) => void) {
  const socket = new Socket("/socket")
  socket.onOpen(() => onConnection(true))
  socket.onClose(() => onConnection(false))
  socket.onError(() => onConnection(false))
  socket.connect()
  const channel = socket.channel("runs")
  channel.on("run_updated", onUpdate)
  channel.join()
  return socket
}
