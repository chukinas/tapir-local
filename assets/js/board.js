// Pans and zooms the board. The server draws it; this only moves the view.

const PAD = 48            // room around whatever is framed
const BAND_LEFT = 16      // the Next Up Band's distance from the left edge
const FRAME_ZOOM = [0.1, 1.35]
const WHEEL_ZOOM = [0.12, 3]
const WHEEL_STEP = 1.12

const clamp = (value, [low, high]) => Math.min(high, Math.max(low, value))

export const Board = {
  mounted() {
    this.view = {x: 0, y: 0, zoom: 1}
    this.followsNextUp = false
    this.held = null       // the task last ticked, kept still while the board moves

    this.el.addEventListener("wheel", (event) => this.onWheel(event), {passive: false})
    this.el.addEventListener("pointerdown", (event) => this.onPointerDown(event), true)
    // The browser's own middle-click scrolling would fight the pan.
    this.el.addEventListener("mousedown", (event) => {
      if (event.button === 1) event.preventDefault()
    })
    this.el.addEventListener("click", (event) => {
      const tick = event.target.closest("[role=checkbox]")
      if (tick) this.held = this.ownerOf(tick)
    }, true)
    // A drawn tick box isn't a button, so it needs its keys spelled out.
    this.el.addEventListener("keydown", (event) => {
      const tick = event.target.closest("g[role=checkbox]")
      if (!tick || (event.key !== "Enter" && event.key !== " ")) return
      event.preventDefault()
      tick.dispatchEvent(new MouseEvent("click", {bubbles: true}))
    })
    this.el.addEventListener("board:fit-next-up", () => this.setFollowsNextUp(true))

    this.resizes = new ResizeObserver(() => this.frame())
    this.resizes.observe(this.el)
  },

  destroyed() {
    this.resizes.disconnect()
  },

  beforeUpdate() {
    this.before = this.nodes()
  },

  updated() {
    if (this.followsNextUp && this.el.dataset.band) this.frame()
    else {
      this.followsNextUp = false
      this.holdStill()
      this.apply()
    }
    this.held = null
  },

  // Every box, gate and card on the board, by id.
  nodes() {
    const nodes = new Map()
    this.el.querySelectorAll("[data-node]").forEach(({dataset: d}) => {
      nodes.set(d.node, {box: d.box, x: +d.x, y: +d.y, w: +d.w, h: +d.h})
    })
    return nodes
  },

  ownerOf(tick) {
    const header = tick.closest("[data-header-of]")
    return header ? header.dataset.headerOf : tick.closest("[data-node]")?.dataset.node
  },

  apply() {
    const {x, y, zoom} = this.view
    this.el.querySelector("#board-view").setAttribute("transform", `translate(${x} ${y}) scale(${zoom})`)
    // CSS zoom lays the cards' text out again at its size on screen, so it
    // stays as crisp as the drawing's. It scales the pan too, hence the division.
    const cards = this.el.querySelector("#board-cards")
    cards.style.zoom = zoom
    cards.style.transform = `translate(${x / zoom}px, ${y / zoom}px)`
    // The names of boxes and gates hold their size on screen when zoomed out.
    this.el.style.setProperty("--label-growth", Math.max(1, 1 / zoom))
    document.getElementById("fit-next-up")?.setAttribute("aria-pressed", this.followsNextUp)
  },

  setFollowsNextUp(on) {
    this.followsNextUp = on
    if (on) this.frame()
  },

  // Fits the Next Up Band while following it, or else the whole board.
  frame() {
    const {width, height} = this.el.getBoundingClientRect()
    const nodes = [...this.nodes().values()]
    if (!width || !height || !nodes.length) return

    if (this.followsNextUp && this.el.dataset.band) {
      const [x, y, w, h] = this.el.dataset.band.split(" ").map(Number)
      const zoom = clamp(Math.min((width - BAND_LEFT - PAD) / w, (height - PAD * 2) / h), FRAME_ZOOM)
      this.view = {x: BAND_LEFT - x * zoom, y: (height - h * zoom) / 2 - y * zoom, zoom}
    } else {
      const left = Math.min(...nodes.map((n) => n.x))
      const right = Math.max(...nodes.map((n) => n.x + n.w))
      const top = Math.min(...nodes.map((n) => n.y)) - 10
      const bottom = Math.max(...nodes.map((n) => n.y + n.h))
      const zoom = clamp(Math.min((width - PAD * 2) / (right - left), (height - PAD * 2) / (bottom - top)), FRAME_ZOOM)
      this.view = {
        x: (width - (left + right) * zoom) / 2,
        y: (height - (top + bottom) * zoom) / 2,
        zoom,
      }
    }
    this.apply()
  },

  // Keeps the task just ticked where it was on screen; if it left the board,
  // its box; failing that, whatever was nearest the middle of the view.
  holdStill() {
    const {before, view} = this
    const after = this.nodes()
    const candidates = [this.held, before.get(this.held)?.box]
    let id = candidates.find((id) => before.has(id) && after.has(id))

    if (!id) {
      const {width, height} = this.el.getBoundingClientRect()
      const middle = {x: (width / 2 - view.x) / view.zoom, y: (height / 2 - view.y) / view.zoom}
      const distance = (n) => Math.hypot(n.x + n.w / 2 - middle.x, n.y + n.h / 2 - middle.y)
      id = [...before.keys()]
        .filter((id) => after.has(id))
        .sort((a, b) => distance(before.get(a)) - distance(before.get(b)))[0]
    }
    if (!id) return this.frame()

    view.x += (before.get(id).x - after.get(id).x) * view.zoom
    view.y += (before.get(id).y - after.get(id).y) * view.zoom
  },

  onWheel(event) {
    event.preventDefault()
    if (!event.deltaY) return
    const {left, top} = this.el.getBoundingClientRect()
    const {x, y, zoom} = this.view
    const next = clamp(zoom * (event.deltaY < 0 ? WHEEL_STEP : 1 / WHEEL_STEP), WHEEL_ZOOM)
    const [pointerX, pointerY] = [event.clientX - left, event.clientY - top]
    this.view = {
      x: pointerX - (pointerX - x) * (next / zoom),
      y: pointerY - (pointerY - y) * (next / zoom),
      zoom: next,
    }
    this.followsNextUp = false
    this.apply()
  },

  // The middle button pans from anywhere, the left one from empty board.
  onPointerDown(event) {
    const onEmptyBoard = event.target.id === "board-drawing"
    if (event.button !== 1 && !(event.button === 0 && onEmptyBoard)) return
    event.preventDefault()

    const start = {x: event.clientX - this.view.x, y: event.clientY - this.view.y}
    const stop = new AbortController()
    const end = () => stop.abort()
    window.addEventListener("pointermove", (move) => {
      this.view.x = move.clientX - start.x
      this.view.y = move.clientY - start.y
      this.followsNextUp = false
      this.apply()
    }, {signal: stop.signal})
    window.addEventListener("pointerup", end, {signal: stop.signal})
    window.addEventListener("pointercancel", end, {signal: stop.signal})
  },
}
