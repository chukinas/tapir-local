// Pans and zooms the board. The server draws it; this moves the view, and
// glides what moved from its old place to its new one.

const PAD = 48            // room around whatever is framed
const BAND_LEFT = 16      // the Next Up Band's distance from the left edge
const FRAME_ZOOM = [0.1, 1.35]
const WHEEL_ZOOM = [0.12, 3]
const WHEEL_STEP = 1.12
const GLIDE = 480         // ms for things to reach their new places
const EASE = "cubic-bezier(0.65, 0, 0.35, 1)"   // in and out, cubic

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
    // Cards and drawn tick boxes aren't buttons, so they need their keys
    // spelled out.
    this.el.addEventListener("keydown", (event) => {
      if (event.target.closest("button") || (event.key !== "Enter" && event.key !== " ")) return
      if (!event.target.closest("[phx-click]")) return
      event.preventDefault()
      event.target.dispatchEvent(new MouseEvent("click", {bubbles: true}))
    })
    this.handleEvent("centre", ({uuid}) => this.centreOn(uuid))
    // Group Tunnel Vision opening or closing frames what is shown.
    this.handleEvent("fit", () => {
      this.followsNextUp = false
      this.frame()
    })
    this.el.addEventListener("board:fit-next-up", () => this.setFollowsNextUp(true))

    // The first size frames the board; a new one keeps the middle of the
    // view where it was.
    this.size = null
    this.resizes = new ResizeObserver(() => this.resized())
    this.resizes.observe(this.el)
  },

  destroyed() {
    this.resizes.disconnect()
  },

  beforeUpdate() {
    this.before = this.nodes()
    // a dropped card glides on from where it was let go
    const dropped = this.dropped && this.before.get(this.dropped.id)
    if (dropped) {
      dropped.x += this.dropped.x
      dropped.y += this.dropped.y
    }
    this.linksBefore = this.links()
    this.selectedBefore = this.el.dataset.selected
  },

  updated() {
    this.stopPan()
    const from = {...this.view}
    if (this.followsNextUp && this.el.dataset.band) this.frame()
    else {
      this.followsNextUp = false
      this.holdStill()
      if (this.el.dataset.selected !== this.selectedBefore) this.bringIntoView(this.el.dataset.selected)
      this.apply()
    }
    this.held = null
    if (this.dropped) {
      const card = this.el.querySelector(`#board-cards [data-node="${CSS.escape(this.dropped.id)}"]`)
      if (card) card.style.translate = ""
      this.dropped = null
    }
    this.glide(from)
  },

  // Pans a task just selected out from under the details or the window's
  // edge, to the middle of what is left in view, at the same zoom.
  bringIntoView(uuid) {
    const node = this.nodes().get(uuid)
    if (!node) return
    const {height} = this.el.getBoundingClientRect()
    const width = this.openWidth()
    const {x, y, zoom} = this.view
    const [left, top] = [node.x * zoom + x, node.y * zoom + y]
    const [right, bottom] = [left + node.w * zoom, top + node.h * zoom]
    // one wider or taller than the view counts as shown while it fills it
    const shownAcross = node.w * zoom > width ? left < width && right > 0 : left >= 0 && right <= width
    const shownDown = node.h * zoom > height ? top < height && bottom > 0 : top >= 0 && bottom <= height
    if (shownAcross && shownDown) return
    this.view = {
      x: width / 2 - (node.x + node.w / 2) * zoom,
      y: height / 2 - (node.y + node.h / 2) * zoom,
      zoom,
    }
  },

  // Each link's path, by its ends.
  links() {
    const links = new Map()
    this.el.querySelectorAll("[data-link]").forEach((link) => {
      links.set(link.dataset.link, link.querySelector("path").getAttribute("d"))
    })
    return links
  },

  // Everything drawn for one box, gate or card: a box's title too.
  parts(id) {
    const key = CSS.escape(id)
    return this.el.querySelectorAll(`[data-node="${key}"], [data-header-of="${key}"]`)
  },

  // Moves each thing from where it was to where it is, fades in what is new,
  // and pans the view from `from` in step. What left fades out by itself.
  glide(from) {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    const before = this.before
    const timing = {duration: GLIDE, easing: EASE}

    this.nodes().forEach((now, id) => {
      const was = before.get(id)
      const parts = this.parts(id)
      parts.forEach((part) => part.getAnimations().forEach((animation) => animation.cancel()))
      if (!was) {
        parts.forEach((part) => part.animate({opacity: [0, getComputedStyle(part).opacity]}, timing))
        return
      }
      const [dx, dy] = [was.x - now.x, was.y - now.y]
      const resized = was.w !== now.w || was.h !== now.h
      if (!dx && !dy && !resized) return
      parts.forEach((part) => {
        const frames = {translate: [`${dx}px ${dy}px`, "0px 0px"]}
        // a card or a box's outline also grows or shrinks to its new size
        if (resized && part.matches("[data-node]:not(g)")) {
          frames.width = [`${was.w}px`, `${now.w}px`]
          frames.height = [`${was.h}px`, `${now.h}px`]
        }
        part.animate(frames, timing)
      })
    })

    this.el.querySelectorAll("[data-link]").forEach((link) => {
      const was = this.linksBefore.get(link.dataset.link)
      const paths = link.querySelectorAll("path")
      const now = paths[0].getAttribute("d")
      if (was === now) return
      if (!was) return void link.animate({opacity: [0, 1]}, timing)
      paths.forEach((path) => path.animate({d: [`path("${was}")`, `path("${now}")`]}, timing))
    })

    // the view may move with nothing else, to bring a selection into view
    this.panFrom(from)
  },

  // The pan that keeps the view still runs in step with the glide, or the
  // board would jump first and slide second.
  panFrom(from) {
    const to = {...this.view}
    if (from.x === to.x && from.y === to.y && from.zoom === to.zoom) return
    const start = performance.now()
    const ease = (t) => (t < 0.5 ? 4 * t * t * t : 1 - (-2 * t + 2) ** 3 / 2)
    const pan = (now) => {
      if (this.pan !== pan) return
      const t = Math.min(1, (now - start) / GLIDE)
      const e = ease(t)
      this.view = {
        x: from.x + (to.x - from.x) * e,
        y: from.y + (to.y - from.y) * e,
        zoom: from.zoom + (to.zoom - from.zoom) * e,
      }
      this.apply()
      if (t < 1) requestAnimationFrame(pan)
      else this.pan = null
    }
    this.pan = pan
    this.view = from
    this.apply()
    requestAnimationFrame(pan)
  },

  // The view moves where it is told, from wherever a glide's pan has got to.
  stopPan() {
    this.pan = null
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
    // The names of boxes and gates hold their size on screen when zoomed out,
    // and the selected task's outline at any zoom.
    this.el.style.setProperty("--label-growth", Math.max(1, 1 / zoom))
    this.el.style.setProperty("--unzoom", 1 / zoom)
    document.getElementById("fit-next-up")?.setAttribute("aria-pressed", this.followsNextUp)
  },

  resized() {
    const {width, height} = this.el.getBoundingClientRect()
    const was = this.size
    this.size = {width, height}
    if (!was?.width || !was?.height || (this.followsNextUp && this.el.dataset.band)) return this.frame()
    this.stopPan()
    this.view.x += (width - was.width) / 2
    this.view.y += (height - was.height) / 2
    this.apply()
  },

  setFollowsNextUp(on) {
    this.followsNextUp = on
    if (on) this.frame()
  },

  // How wide a strip of the board the task details leave in view.
  openWidth() {
    const {width} = this.el.getBoundingClientRect()
    const covered = this.el.parentElement.querySelector("[data-side-panel]")?.offsetWidth ?? 0
    return width - covered > 200 ? width - covered : width
  },

  // Fits the Next Up Band while following it, or else the whole board.
  frame() {
    this.stopPan()
    const {height} = this.el.getBoundingClientRect()
    const width = this.openWidth()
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

  // Brings a task to the middle of the board that the details leave in view.
  centreOn(uuid) {
    const node = this.nodes().get(uuid)
    if (!node) return
    this.stopPan()
    const {height} = this.el.getBoundingClientRect()
    const zoom = this.view.zoom < 0.6 ? 0.75 : this.view.zoom
    this.view = {
      x: this.openWidth() / 2 - (node.x + node.w / 2) * zoom,
      y: height / 2 - (node.y + node.h / 2) * zoom,
      zoom,
    }
    this.followsNextUp = false
    this.apply()
  },

  // Keeps the task just ticked where it was on screen, or else the selected
  // one; if it left the board, its box; failing that, whatever was nearest the middle of the view.
  holdStill() {
    const {before, view} = this
    const after = this.nodes()
    const selected = this.el.dataset.selected ?? this.selectedBefore
    const candidates = [this.held, before.get(this.held)?.box, selected, before.get(selected)?.box]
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
    this.stopPan()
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

  // The middle button pans from anywhere, the left one from empty board, or
  // drags the card it presses on.
  onPointerDown(event) {
    if (this.onCardPress(event)) return
    const onEmptyBoard = event.target.id === "board-drawing"
    if (event.button !== 1 && !(event.button === 0 && onEmptyBoard)) return
    event.preventDefault()
    this.stopPan()
    // Leaving a text box is what saves it.
    document.activeElement?.blur()

    const from = {x: event.clientX, y: event.clientY}
    let moved = false
    const start = {x: event.clientX - this.view.x, y: event.clientY - this.view.y}
    const stop = new AbortController()
    const end = () => {
      stop.abort()
      if (!moved && onEmptyBoard && event.button === 0) this.pushEvent("deselect", {})
    }
    window.addEventListener("pointermove", (move) => {
      if (!moved && Math.hypot(move.clientX - from.x, move.clientY - from.y) < 4) return
      moved = true
      this.view.x = move.clientX - start.x
      this.view.y = move.clientY - start.y
      this.followsNextUp = false
      this.apply()
    }, {signal: stop.signal})
    window.addEventListener("pointerup", end, {signal: stop.signal})
    window.addEventListener("pointercancel", end, {signal: stop.signal})
  },

  // A left press on a card that moves a little carries the card: into a box,
  // out of its box onto empty board, or, anywhere else, back where it was.
  // A plain click still selects it.
  onCardPress(event) {
    if (event.button !== 0 || this.el.dataset.drag !== "true") return false
    const card = event.target.closest("#board-cards [data-node]")
    if (!card || event.target.closest("button, input, textarea, a, [role=checkbox]")) return false

    const from = {x: event.clientX, y: event.clientY}
    let drag = null
    const stop = new AbortController()
    const {signal} = stop

    const finish = (box) => {
      stop.abort()
      if (!drag) return
      // the click that ends the drag selects nothing
      const swallow = (click) => click.stopPropagation()
      window.addEventListener("click", swallow, {capture: true, once: true})
      setTimeout(() => window.removeEventListener("click", swallow, {capture: true}))
      this.showDrop(null)
      delete card.dataset.dragging
      if (box === undefined) return this.settle(card)

      const id = card.dataset.node
      this.dropped = {id, ...drag.offset}
      // the box it goes in, or the one it leaves, stays still on screen
      this.held = box ?? card.dataset.box
      this.pushEvent("drop_in_group", {uuid: id, box}, () => {
        // nothing changed, so it goes back
        if (this.dropped?.id === id) {
          this.dropped = null
          this.held = null
          this.settle(card)
        }
      })
    }

    window.addEventListener("pointermove", (move) => {
      if (!drag) {
        if (Math.hypot(move.clientX - from.x, move.clientY - from.y) < 4) return
        drag = {offset: {x: 0, y: 0}, target: null}
        card.dataset.dragging = ""
        // Leaving a text box is what saves it.
        document.activeElement?.blur()
      }
      const {zoom} = this.view
      window.getSelection()?.removeAllRanges()
      drag.offset = {x: (move.clientX - from.x) / zoom, y: (move.clientY - from.y) / zoom}
      card.style.translate = `${drag.offset.x}px ${drag.offset.y}px`
      drag.target = this.dropTarget(card, move)
      this.showDrop(drag.target)
    }, {signal})
    window.addEventListener("pointerup", () => {
      finish(drag?.target?.accepts ? drag.target.box : undefined)
    }, {signal})
    window.addEventListener("pointercancel", () => finish(undefined), {signal})
    // Escape puts it back, and closes nothing else.
    window.addEventListener("keydown", (key) => {
      if (key.key !== "Escape" || !drag) return
      key.preventDefault()
      key.stopImmediatePropagation()
      finish(undefined)
    }, {signal, capture: true})
    return true
  },

  // What the card would be dropped on at the pointer: the innermost box
  // there, its outline and its cards alike, or the empty board.
  dropTarget(card, {clientX, clientY}) {
    const {left, top} = this.el.getBoundingClientRect()
    const {x, y, zoom} = this.view
    const point = {x: (clientX - left - x) / zoom, y: (clientY - top - y) / zoom}
    const inside = ({dataset: d}) =>
      point.x >= +d.x && point.x <= +d.x + +d.w && point.y >= +d.y && point.y <= +d.y + +d.h
    const area = ({dataset: d}) => d.w * d.h
    const box = [...this.el.querySelectorAll("rect[data-node]")]
      .filter(inside)
      .sort((a, b) => area(a) - area(b))[0]
    if (box) return {box: box.dataset.node, element: box, accepts: box.dataset.node !== card.dataset.box}

    const under = document.elementFromPoint(clientX, clientY)
    if (!under || !this.el.contains(under) || under.closest("[data-node]")) return {accepts: false}
    return {box: null, accepts: card.dataset.box !== undefined}
  },

  // Marks the box a drop would go to, as taking the card or not.
  showDrop(target) {
    this.el.querySelectorAll("[data-drop]").forEach((box) => delete box.dataset.drop)
    if (target?.element) target.element.dataset.drop = target.accepts ? "accept" : "refuse"
  },

  // Glides a card back from where it was dragged.
  settle(card) {
    const from = card.style.translate
    card.style.translate = ""
    if (from) card.animate({translate: [from, "0px 0px"]}, {duration: GLIDE / 2, easing: EASE})
  },
}
