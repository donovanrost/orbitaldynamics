import land from "../data/land.json"

const COLORS = ["#c3f17b", "#6bc9e0", "#c7a0ed", "#f2b873", "#e786aa", "#92b1ff"]
const radians = d => d * Math.PI / 180
const wrap = d => ((d + 180) % 360 + 360) % 360 - 180
const pad = n => String(Math.floor(n)).padStart(2, "0")
const clock = s => `${pad(s / 60)}:${pad(s % 60)}`
const pretty = v => Math.abs(v) > 0 && Math.abs(v) < .01 ? v.toExponential(1) : Number(v.toFixed(2)).toString()

function interpolate(points, time) {
  if (!points.length) return null
  let low = 0, high = points.length - 1
  while (low < high) {
    const mid = Math.ceil((low + high) / 2)
    if (points[mid].t <= time) low = mid
    else high = mid - 1
  }
  const a = points[low], b = points[Math.min(low + 1, points.length - 1)]
  const f = b.t === a.t ? 0 : Math.max(0, Math.min(1, (time - a.t) / (b.t - a.t)))
  return {t: time, lon: wrap(a.lon + wrap(b.lon - a.lon) * f), lat: a.lat + (b.lat - a.lat) * f,
    sun_lon: wrap(a.sun_lon + wrap(b.sun_lon - a.sun_lon) * f), sun_lat: a.sun_lat + (b.sun_lat - a.sun_lat) * f}
}

export const MissionExplorer = {
  mounted() {
    this.playing = false
    this.speed = 30
    this.layers = {night: true, tracks: true}
    this.listeners = []
    this.bind(this.el.querySelector('[data-action="play"]'), "click", () => {
      if (this.time >= this.end) this.time = this.start
      this.playing = !this.playing
      this.updateButton()
    })
    this.bind(this.el.querySelector('[data-action="reset"]'), "click", () => {
      this.time = this.start; this.playing = false; this.updateButton(); this.draw()
    })
    this.bind(this.el.querySelector('[data-action="scrub"]'), "input", e => {
      this.time = this.start + Number(e.target.value) / 1000 * (this.end - this.start)
      this.draw()
    })
    this.bind(this.el.querySelector('[data-action="speed"]'), "change", e => this.speed = Number(e.target.value))
    this.el.querySelectorAll("[data-layer]").forEach(input => this.bind(input, "change", e => {
      this.layers[e.target.dataset.layer] = e.target.checked; this.draw()
    }))
    this.observer = new ResizeObserver(() => this.resize())
    this.el.querySelectorAll("canvas").forEach(canvas => this.observer.observe(canvas.parentElement))
    this.load()
    this.tick = now => {
      if (this.playing && this.last) {
        this.time = Math.min(this.end, this.time + Math.min((now - this.last) / 1000, .1) * this.speed)
        if (this.time >= this.end) {this.playing = false; this.updateButton()}
        this.draw()
      }
      this.last = now
      this.frame = requestAnimationFrame(this.tick)
    }
    this.frame = requestAnimationFrame(this.tick)
  },
  bind(element, event, callback) {
    element.addEventListener(event, callback)
    this.listeners.push([element, event, callback])
  },
  updated() {this.load()},
  load() {
    const payload = JSON.parse(this.el.dataset.visualization)
    const sameRun = this.runId === payload.run_id
    this.runId = payload.run_id
    this.result = payload.result
    this.stage = this.result.stages?.[payload.stage]
    this.start = this.result.mission.epoch_s
    this.end = this.start + this.result.mission.duration_s
    if (!sameRun || this.time === undefined) this.time = this.start
    this.time = Math.max(this.start, Math.min(this.time, this.end))
    this.el.querySelector("[data-legend]").replaceChildren(...this.result.tracks.map((track, i) => {
      const label = document.createElement("span")
      const dot = document.createElement("i"); dot.style.background = COLORS[i % COLORS.length]
      label.append(dot, document.createTextNode(track.id)); return label
    }))
    this.el.querySelector('[data-readout="state"]').textContent = this.stage ? "SIMULATION PLAYBACK" : this.result.tracks.length ? "TRAJECTORY PREVIEW" : "COMPUTING TRAJECTORIES"
    this.resize()
  },
  resize() {
    this.el.querySelectorAll("canvas").forEach(canvas => {
      const rect = canvas.parentElement.getBoundingClientRect(), ratio = window.devicePixelRatio || 1
      canvas.width = Math.round(rect.width * ratio); canvas.height = Math.round(rect.height * ratio)
      canvas.style.width = `${rect.width}px`; canvas.style.height = `${rect.height}px`
      canvas.getContext("2d").setTransform(ratio, 0, 0, ratio, 0, 0)
    })
    this.draw()
  },
  context(id) {
    const canvas = this.el.querySelector(`#${id}`)
    return [canvas.getContext("2d"), canvas.clientWidth, canvas.clientHeight]
  },
  updateButton() {
    const button = this.el.querySelector('[data-action="play"]')
    button.textContent = this.playing ? "Ⅱ" : "▶"
    button.setAttribute("aria-label", this.playing ? "Pause simulation" : "Play simulation")
  },
  draw() {
    if (!this.result) return
    this.drawMap(); this.drawTimeline(); this.drawChart()
    this.el.querySelector('[data-action="scrub"]').value = (this.time - this.start) / (this.end - this.start) * 1000
    this.el.querySelector('[data-readout="clock"]').textContent = `T + ${clock(this.time - this.start)}`
    const utc = new Date(Date.UTC(2000, 0, 1, 12) + this.time * 1000)
    this.el.querySelector('[data-readout="utc"]').textContent = utc.toISOString().replace("T", " · ").slice(0, 24) + " UTC"
  },
  drawMap() {
    const [ctx, w, h] = this.context("orbit-canvas")
    if (!w || !h) return
    const project = (lon, lat) => [(lon + 180) / 360 * w, (90 - lat) / 180 * h]
    ctx.clearRect(0, 0, w, h)
    ctx.fillStyle = "#0c151d"; ctx.fillRect(0, 0, w, h)
    const glow = ctx.createRadialGradient(w * .45, h * .5, 0, w * .45, h * .5, w * .6)
    glow.addColorStop(0, "#152630"); glow.addColorStop(1, "#0c151d")
    ctx.fillStyle = glow; ctx.fillRect(0, 0, w, h)
    ctx.strokeStyle = "#25313b"; ctx.lineWidth = .6
    for (let lon = -180; lon <= 180; lon += 30) {
      const [x] = project(lon, 0); ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, h); ctx.stroke()
    }
    for (let lat = -60; lat <= 60; lat += 30) {
      const [, y] = project(0, lat); ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke()
    }
    ctx.fillStyle = "#293a43"; ctx.strokeStyle = "#40535a"; ctx.lineWidth = .65
    land.features.forEach(feature => {
      const polygons = feature.geometry.type === "Polygon" ? [feature.geometry.coordinates] : feature.geometry.coordinates
      polygons.forEach(polygon => {
        ctx.beginPath()
        polygon.forEach(ring => {
          ring.forEach(([lon, lat], i) => {
            const [x, y] = project(lon, lat); i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y)
          }); ctx.closePath()
        }); ctx.fill("evenodd"); ctx.stroke()
      })
    })
    const position = interpolate(this.result.tracks[0]?.points || [], this.time)
    if (this.layers.night && position) {
      // Dot product with the same report environment's Sun direction in body-fixed coordinates.
      const phi = radians(position.sun_lat)
      for (let lon = -180; lon < 180; lon += 3) for (let lat = -90; lat < 90; lat += 3) {
        const cosine = Math.sin(radians(lat + 1.5)) * Math.sin(phi) + Math.cos(radians(lat + 1.5)) * Math.cos(phi) * Math.cos(radians(lon + 1.5 - position.sun_lon))
        if (cosine < .04) {
          ctx.fillStyle = `rgba(0,5,12,${Math.min(.61, Math.max(0, (.04 - cosine) * 5))})`
          const [x, y] = project(lon, lat + 3); ctx.fillRect(x, y, w / 120 + .3, h / 60 + .3)
        }
      }
    }
    if (this.layers.tracks) this.result.tracks.forEach((track, i) => {
      const color = COLORS[i % COLORS.length]
      const trace = (points, alpha, dash) => {
        ctx.strokeStyle = color; ctx.globalAlpha = alpha; ctx.lineWidth = 1.5; ctx.setLineDash(dash)
        ctx.beginPath(); let previous
        points.forEach(p => {
          const [x, y] = project(p.lon, p.lat)
          if (!previous || Math.abs(p.lon - previous.lon) > 180) ctx.moveTo(x, y); else ctx.lineTo(x, y)
          previous = p
        }); ctx.stroke(); ctx.globalAlpha = 1; ctx.setLineDash([])
      }
      trace(track.points, .55, [4, 5])
      const current = interpolate(track.points, this.time)
      if (!current) return
      trace([...track.points.filter(p => p.t <= this.time), current], .95, [])
      const [x, y] = project(current.lon, current.lat)
      ctx.shadowColor = color; ctx.shadowBlur = 16; ctx.fillStyle = color
      ctx.beginPath(); ctx.arc(x, y, 4, 0, Math.PI * 2); ctx.fill(); ctx.shadowBlur = 0
      ctx.strokeStyle = color; ctx.lineWidth = 1; ctx.beginPath(); ctx.arc(x, y, 10, 0, Math.PI * 2); ctx.stroke()
      ctx.font = "10px ui-monospace, monospace"; ctx.fillText(track.id, Math.min(w - 100, x + 15), y - 10 - i * 2)
    })
    const targets = new Map()
    this.result.mission.requests.filter(r => r.target).forEach(request => {
      const target = request.target, key = `${target.longitude_deg}:${target.latitude_deg}`
      const group = targets.get(key) || {...target, ids: new Set()}
      group.ids.add(target.id); targets.set(key, group)
    })
    targets.forEach(target => {
      const [x, y] = project(target.longitude_deg, target.latitude_deg)
      ctx.strokeStyle = "#f5c28a"; ctx.fillStyle = "#f5c28a"; ctx.lineWidth = 1
      ctx.strokeRect(x - 4, y - 4, 8, 8); ctx.beginPath(); ctx.arc(x, y, 12, 0, Math.PI * 2); ctx.stroke()
      ctx.font = "10px ui-monospace, monospace"
      const label = target.ids.size > 1 ? `${target.ids.size} colocated targets` : target.id.replace("synthetic-", "")
      ctx.fillText(label, Math.min(w - 160, x + 16), y + 19)
    })
    this.stage?.activities.filter(a => this.time >= a.starts_at_s && this.time <= a.ends_at_s).forEach(a => {
      const index = this.result.tracks.findIndex(t => t.id === a.asset_id)
      const current = interpolate(this.result.tracks[index]?.points || [], this.time)
      const request = this.result.mission.requests.find(r => r.id === a.request_id)
      if (!current || !request?.target) return
      const [x, y] = project(current.lon, current.lat), [tx, ty] = project(request.target.longitude_deg, request.target.latitude_deg)
      ctx.strokeStyle = COLORS[index % COLORS.length]; ctx.globalAlpha = .7
      ctx.beginPath(); ctx.moveTo(x, y); ctx.lineTo(tx, ty); ctx.stroke(); ctx.globalAlpha = 1
    })
    ctx.font = "9px ui-monospace, monospace"; ctx.fillStyle = "#73828b"
    for (const lat of [-60, -30, 0, 30, 60]) ctx.fillText(`${Math.abs(lat)}°${lat > 0 ? "N" : lat < 0 ? "S" : ""}`, 10, project(0, lat)[1] - 5)
  },
  drawTimeline() {
    const [ctx, w, h] = this.context("timeline-canvas")
    ctx.clearRect(0, 0, w, h)
    const left = 110, right = 24, top = 20, bottom = 30, span = w - left - right
    const x = t => left + (t - this.start) / (this.end - this.start) * span
    ctx.font = "10px ui-monospace, monospace"
    for (let i = 0; i <= 4; i++) {
      const px = left + span * i / 4
      ctx.strokeStyle = "#25303a"; ctx.beginPath(); ctx.moveTo(px, top); ctx.lineTo(px, h - bottom); ctx.stroke()
      ctx.fillStyle = "#7b8b96"; ctx.fillText(`+${clock((this.end - this.start) * i / 4)}`, px - 13, h - 10)
    }
    this.result.mission.assets.forEach((asset, i, assets) => {
      const y = top + (h - top - bottom) / assets.length * (i + .5)
      ctx.fillStyle = COLORS[i % COLORS.length]; ctx.beginPath(); ctx.arc(13, y, 3, 0, Math.PI * 2); ctx.fill()
      ctx.fillStyle = "#b6c4cd"; ctx.fillText(asset.id, 25, y + 3)
      ctx.strokeStyle = "#1d2831"; ctx.beginPath(); ctx.moveTo(left, y); ctx.lineTo(w - right, y); ctx.stroke()
      this.stage?.opportunities.filter(o => o.asset_id === asset.id).forEach(o => {
        ctx.fillStyle = COLORS[i % COLORS.length] + "25"; ctx.strokeStyle = COLORS[i % COLORS.length] + "65"
        const start = Math.max(this.start, o.starts_at_s), end = Math.min(this.end, o.ends_at_s)
        ctx.fillRect(x(start), y - 12, Math.max(2, x(end) - x(start)), 24)
        ctx.strokeRect(x(start), y - 12, Math.max(2, x(end) - x(start)), 24)
      })
      this.stage?.activities.filter(a => a.asset_id === asset.id).forEach(a => {
        ctx.fillStyle = COLORS[i % COLORS.length]
        const width = Math.max(3, x(a.ends_at_s) - x(a.starts_at_s))
        ctx.fillRect(x(a.starts_at_s), y - 8, width, 16)
        if (width > 60) {ctx.fillStyle = "#142014"; ctx.fillText(a.request_id, x(a.starts_at_s) + 5, y + 3)}
      })
    })
    ctx.strokeStyle = "#f1eee5"; ctx.lineWidth = 1; ctx.setLineDash([3, 3]); ctx.beginPath(); ctx.moveTo(x(this.time), 9); ctx.lineTo(x(this.time), h - bottom); ctx.stroke(); ctx.setLineDash([])
  },
  drawChart() {
    const [ctx, w, h] = this.context("resource-canvas")
    ctx.clearRect(0, 0, w, h)
    let series, threshold, label
    if (this.stage?.resources.length) {
      series = this.stage.resources.map(r => ({id: r.asset_id, points: r.points}))
      threshold = this.stage.resources[0].reserve_wh; label = "Reserve"
    } else {
      series = this.stage?.analyses.slice(0, 1).map(a => ({id: a.asset_id, points: a.samples.filter(p => Number.isFinite(p.irradiance)).map(p => ({t: p.t, value: p.irradiance}))})) || []
      threshold = this.result.mission.requests[0]?.parameters.minimum_irradiance_w_m2; label = "Requested"
    }
    if (!series.length || !series[0].points.length) {
      ctx.font = "12px system-ui, sans-serif"; ctx.fillStyle = "#7b8b96"; ctx.textAlign = "center"
      ctx.fillText("Run a study to explore sampled results", w / 2, h / 2); ctx.textAlign = "left"; return
    }
    const left = 58, right = 20, top = 17, bottom = 30
    const max = Math.max(...series.flatMap(s => s.points.map(p => p.value)), threshold || 0, .000001) * 1.15
    const x = t => left + (t - this.start) / (this.end - this.start) * (w - left - right)
    const y = v => h - bottom - v / max * (h - top - bottom)
    ctx.font = "9px ui-monospace, monospace"
    for (let i = 0; i <= 3; i++) {
      const value = max * i / 3
      ctx.strokeStyle = "#25303a"; ctx.beginPath(); ctx.moveTo(left, y(value)); ctx.lineTo(w - right, y(value)); ctx.stroke()
      ctx.fillStyle = "#7b8b96"; ctx.fillText(pretty(value), 6, y(value) + 3)
    }
    if (Number.isFinite(threshold)) {
      ctx.strokeStyle = "#d6a96d"; ctx.setLineDash([3, 4]); ctx.beginPath(); ctx.moveTo(left, y(threshold)); ctx.lineTo(w - right, y(threshold)); ctx.stroke(); ctx.setLineDash([])
      ctx.fillStyle = "#d6a96d"; ctx.fillText(label, w - 78, y(threshold) - 5)
    }
    series.forEach((s, i) => {
      ctx.strokeStyle = COLORS[i % COLORS.length]; ctx.lineWidth = 1.6; ctx.beginPath()
      s.points.forEach((p, index) => index === 0 ? ctx.moveTo(x(p.t), y(p.value)) : ctx.lineTo(x(p.t), y(p.value)))
      ctx.stroke()
    })
    ctx.fillStyle = "#7b8b96"; ctx.fillText("+00:00", left, h - 10); ctx.fillText(`+${clock(this.end - this.start)}`, w - 60, h - 10)
    ctx.strokeStyle = "#c1cdd6"; ctx.setLineDash([3, 3]); ctx.beginPath(); ctx.moveTo(x(this.time), top); ctx.lineTo(x(this.time), h - bottom); ctx.stroke(); ctx.setLineDash([])
  },
  destroyed() {
    cancelAnimationFrame(this.frame); this.observer.disconnect()
    this.listeners.forEach(([element, event, callback]) => element.removeEventListener(event, callback))
  }
}
