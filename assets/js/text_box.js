// A text box in the task details. It saves as the cursor leaves it, and takes
// the checklist and line keys the ? panel lists.
// The Tunnel Vision scratchpad is one too, which saves as a new task instead.

const MARKER = /^( *)- \[([ xX])\]( ?)/

export const TextBox = {
  mounted() {
    this.saved = this.el.dataset.saved
    this.el.value = this.saved
    this.size()

    this.el.addEventListener("input", () => this.size())
    this.el.addEventListener("blur", () => this.save())
    this.el.addEventListener("keydown", (event) => this.onKeyDown(event))
    if (this.isNote()) this.el.addEventListener("click", (event) => this.onClick(event))
    if (this.isScratchpad()) {
      this.padSave = document.getElementById("tunnel-vision-pad-save")
      this.el.addEventListener("input", () => this.refreshPad())
      this.padSave.addEventListener("click", () => this.savePad())
    }

    if (this.el.dataset.focus !== undefined) {
      this.el.focus({preventScroll: true})
      if (this.el.dataset.fresh !== undefined) this.el.select()
    }
  },

  updated() {
    const {saved} = this.el.dataset
    if (saved === this.saved) return
    const untouched = this.el.value === this.saved
    this.saved = saved
    if (untouched || document.activeElement !== this.el) this.el.value = saved
    this.size()
  },

  isScratchpad() {
    return this.el.dataset.field === "scratchpad"
  },

  refreshPad() {
    this.padSave.disabled = !this.el.value.trim()
  },

  savePad() {
    if (!this.el.value.trim()) return
    this.pushEvent("save_scratchpad", {scratchpad: this.el.value})
    this.el.value = ""
    this.refreshPad()
    this.size()
  },

  isNote() {
    return !["description", "group-name"].includes(this.el.dataset.field)
  },

  size() {
    this.el.style.height = "auto"
    this.el.style.height = `${Math.min(320, this.el.scrollHeight + 2)}px`
  },

  save() {
    if (this.isScratchpad()) return this.size()
    const {uuid, field, saved} = this.el.dataset
    // A task or group keeps its old name rather than have none.
    if (!this.isNote() && !this.el.value.trim()) this.el.value = saved
    if (this.el.value !== saved) this.pushEvent("set_text", {uuid, field, value: this.el.value})
    else if (this.el.dataset.fresh !== undefined) this.pushEvent("keep_fresh", {})
    this.size()
  },

  onKeyDown(event) {
    if (event.isComposing) return
    const key = event.key.toLowerCase()
    const control = event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey
    const bare = !event.ctrlKey && !event.metaKey && !event.altKey && !event.shiftKey

    if (key === "escape") {
      // A task just added goes with its name untyped: the page handles that.
      const fresh = this.el.dataset.fresh !== undefined
      // the scratchpad keeps what is typed in it
      if (!this.isScratchpad()) this.el.value = this.el.dataset.saved
      if (fresh) return
      event.stopPropagation()
      this.el.blur()
    } else if (control && (key === "j" || key === "k")) {
      event.preventDefault()
      this.moveLine(key === "j")
    } else if (!this.isNote()) {
      const next = this.el.dataset.next && document.getElementById(this.el.dataset.next)
      if (key === "enter") {
        event.preventDefault()
        this.el.blur()
      } else if (key === "tab" && bare && next) {
        event.preventDefault()
        next.focus()
      }
    } else if (key === "enter" && control) {
      event.preventDefault()
      if (this.isScratchpad()) this.savePad()
      else this.el.blur()
    } else if (key === "l" && control) {
      event.preventDefault()
      this.toggleMarker()
    } else if (key === "enter" && bare) {
      this.continueChecklist(event)
    }
  },

  // Types over a range the way a person would, so the box's own undo works.
  type(text, start, end) {
    this.el.focus()
    this.el.setSelectionRange(start, end)
    if (!document.execCommand(text ? "insertText" : "delete", false, text)) {
      this.el.setRangeText(text, start, end, "end")
      this.size()
    }
  },

  lineStart(position) {
    return this.el.value.lastIndexOf("\n", position - 1) + 1
  },

  // To the end of the next line, or of the line above.
  moveLine(down) {
    const {value} = this.el
    const position = down ? this.el.selectionEnd : this.el.selectionStart
    let to
    if (down) {
      const end = value.indexOf("\n", position)
      const next = end < 0 ? -1 : value.indexOf("\n", end + 1)
      to = end < 0 || next < 0 ? value.length : next
    } else {
      to = Math.max(0, this.lineStart(position) - 1)
    }
    this.el.setSelectionRange(to, to)
  },

  // Ctrl+L: a plain line becomes an item; an item is ticked or unticked.
  toggleMarker() {
    const {selectionStart: start, selectionEnd: end, value} = this.el
    const line = this.lineStart(start)
    const marker = MARKER.exec(value.slice(line))
    const at = marker ? line + marker[1].length + 3 : line
    const length = marker ? 2 + marker[3].length : 0
    const text = marker ? `${marker[2] === " " ? "x" : " "}] ` : "- [ ] "
    const move = (position) => position >= at + length ? position + text.length - length : position
    this.type(text, at, at + length)
    this.el.setSelectionRange(move(start), move(end))
  },

  // Enter on an item starts the next one; on an empty item it ends the list.
  continueChecklist(event) {
    const {value} = this.el
    let {selectionStart: start, selectionEnd: end} = this.el
    const markerEnd = (line) => {
      const marker = /^ *- \[[ xX]\] /.exec(value.slice(line))
      return marker ? line + marker[0].length : -1
    }
    const line = this.lineStart(start)
    const textStart = markerEnd(line)
    if (textStart < 0) return
    event.preventDefault()

    const lineEnd = value.indexOf("\n", line) < 0 ? value.length : value.indexOf("\n", line)
    if (start === end && end === textStart && lineEnd === textStart && value.slice(0, end).endsWith("[ ] ")) {
      this.type("\n", line, end)
    } else if (end < textStart) {
      // Before the item's own text: an empty item goes in above it.
      this.type("- [ ] \n", line, line)
      const position = textStart + "- [ ] \n".length
      this.el.setSelectionRange(position, position)
    } else {
      const last = this.lineStart(end)
      if (last > line && end < markerEnd(last)) end = markerEnd(last)
      this.type("\n- [ ] ", Math.max(start, textStart), end)
    }
  },

  // A click between an item's brackets ticks or unticks it.
  onClick(event) {
    const {selectionStart: position, selectionEnd: end, value} = this.el
    if (event.detail !== 1 || event.shiftKey || event.ctrlKey || event.metaKey || event.altKey) return
    if (position !== end) return
    const line = this.lineStart(position)
    const marker = MARKER.exec(value.slice(line))
    if (!marker) return
    const at = line + marker[1].length + 3
    if (position !== at && position !== at + 1) return
    this.type(marker[2] === " " ? "x" : " ", at, at + 1)
    this.el.setSelectionRange(position, position)
  },
}

// The board's search box: Enter steps through the matches, Escape closes it.
export const SearchBox = {
  mounted() {
    this.el.addEventListener("keydown", (event) => {
      if (event.isComposing) return
      if (event.key === "Enter") {
        event.preventDefault()
        this.pushEvent("step_search", {direction: event.shiftKey ? -1 : 1, search: this.el.value})
      } else if (event.key === "Escape") {
        event.stopPropagation()
        this.pushEvent("close_search", {})
      }
    })
  },
}

// The snooze row's day count, stepped by its buttons and the arrow keys.
export const SnoozeCount = {
  mounted() {
    const days = this.el.querySelector("input")
    const unit = this.el.querySelector("[data-unit]")
    const longest = +this.el.dataset.longest
    const name = () => { unit.textContent = +days.value === 1 ? "day" : "days" }
    const step = (by) => {
      const count = /^\d+$/.test(days.value.trim()) ? +days.value : 0
      days.value = Math.min(longest, Math.max(1, count + by))
      name()
    }
    days.addEventListener("input", name)
    days.addEventListener("keydown", (event) => {
      const by = {ArrowUp: 1, ArrowDown: -1}[event.key]
      if (!by) return
      event.preventDefault()
      step(by)
    })
    this.el.querySelectorAll("[data-step]").forEach((button) => {
      button.addEventListener("click", () => step(+button.dataset.step))
    })
    days.focus()
    days.select()
  },
}

// The Tunnel Vision screen: a dialog the browser opens over everything else.
// It closes itself, handing over what is left in the scratchpad.
export const TunnelVisionScreen = {
  mounted() {
    // Escape in a text box only leaves the box. The browser may still ask the
    // dialog to cancel, so that is refused too. Focus may be on the page
    // itself, outside the dialog, so the keys are heard on the window.
    this.onKeyDown = (event) => {
      if (event.key !== "Escape") return
      this.escapedFromBox = !!event.target.closest?.("textarea, input")
      if (this.escapedFromBox) event.preventDefault()
    }
    window.addEventListener("keydown", this.onKeyDown, true)
    this.el.addEventListener("cancel", (event) => {
      if (this.escapedFromBox) event.preventDefault()
      this.escapedFromBox = false
    })
    // However the dialog shuts (Escape, the × button, the page asking), its
    // open attribute goes. Not every browser sends a close event, so that is
    // what is watched.
    this.watcher = new MutationObserver(() => {
      if (this.el.open || this.closed) return
      this.closed = true
      const pad = document.getElementById("tunnel-vision-pad-text")
      // leaving a note box is what saves it
      document.activeElement?.blur()
      this.pushEvent("tunnel_vision_closed", {scratchpad: pad ? pad.value : ""})
    })
    this.watcher.observe(this.el, {attributes: true, attributeFilter: ["open"]})
    this.handleEvent("tunnel_vision_close", () => this.el.open && this.el.close())
    this.el.showModal()
  },

  destroyed() {
    window.removeEventListener("keydown", this.onKeyDown, true)
    this.watcher.disconnect()
  },
}

// The page's own keys, which act while the cursor is outside every text field.
// It also keeps the bid's Tunnel Vision pick in the browser.
export const BidKeys = {
  mounted() {
    const memory = (name) => `tapir:tunnelVision:${name}`
    try {
      const remembered = JSON.parse(localStorage.getItem(memory(this.el.dataset.bid)) || "null")
      if (remembered) this.pushEvent("tunnel_vision_restore", remembered)
    } catch (_error) {
      // a pick that can't be read is no pick
    }
    this.handleEvent("tunnel_vision_remember", ({name, value, forget}) => {
      if (forget) localStorage.removeItem(memory(forget))
      localStorage.setItem(memory(name), JSON.stringify(value))
    })

    this.onKeyDown = (event) => {
      // the Tunnel Vision screen shuts out the page behind it
      if (document.querySelector("dialog[open]")) return
      // an open popover, the shortcuts panel, takes Escape for itself
      if (event.key === "Escape" && document.querySelector(":popover-open")) return
      const typing = event.target.closest?.("input, textarea, select, [contenteditable]")
      if (event.key === "Escape") return this.pushEvent("escape", {})
      if (typing) return
      if ((event.ctrlKey || event.metaKey) && !event.shiftKey && !event.altKey && event.key.toLowerCase() === "z") {
        event.preventDefault()
        return this.pushEvent("undo", {})
      }
      if (event.ctrlKey || event.metaKey || event.altKey || event.repeat) return
      if (event.key === "/") {
        event.preventDefault()
        const box = document.getElementById("search-query")
        if (box) box.select()
        else this.pushEvent("open_search", {})
      } else if (event.key === "Delete") this.pushEvent("delete_selected", {})
      else if (event.key.toLowerCase() === "t") {
        event.preventDefault()
        this.pushEvent("tunnel_vision_key", {})
      }
      else if (event.key.toLowerCase() === "n") {
        event.preventDefault()
        this.pushEvent("add_task", {})
      }
    }
    window.addEventListener("keydown", this.onKeyDown)
  },

  destroyed() {
    window.removeEventListener("keydown", this.onKeyDown)
  },
}
