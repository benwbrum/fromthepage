import { Controller } from "@hotwired/stimulus"
import { destroy, get, patch, post } from "@rails/request.js"

// Connects to data-controller="segmentation-review"
// The split review screen (#6161): every page of the work as a thumbnail, with a header before each page that
// starts a proposed work. The owner splits, merges and retitles works; each change is saved as soon as it is made
// and drawn once the server accepts it. The page thumbnails are built once and never redrawn, so a 2,000-page
// reel stays responsive: splitting inserts a header before a page and merging removes one.
//
// Changes run one at a time, each against the state left by the one before, and every request names the run the
// screen was drawn for, so a stale tab can't change a newer run.
export default class extends Controller {
  static targets = ["list", "counts", "missing", "status", "undoButton", "pageLabel", "pageWork", "image", "text",
                    "splitButton", "mergeButton", "createForm", "createButton"]
  static values = { pages: Array, items: Array, position: Number, runId: Number, runUrl: String, itemsUrl: String,
                    pageUrl: String, thumbnailUrl: String, labels: Object }

  static UNDO_LIMIT = 50

  connect() {
    this.items = new Map(this.itemsValue.map((item) => [item.page_id, item]))
    this.indexOf = new Map(this.pagesValue.map((page, index) => [page.id, index]))
    this.headers = new Map()
    this.details = new Map()
    this.history = []
    this.queue = Promise.resolve()

    this.buildFrames()
    this.items.forEach((item) => this.insertHeader(item))
    this.refresh()
    this.select(Math.min(Math.max(this.positionValue - 1, 0), this.pagesValue.length - 1))
  }

  disconnect() {
    clearTimeout(this.positionTimer)
  }

  // Drawing

  buildFrames() {
    const fragment = document.createDocumentFragment()
    this.frames = this.pagesValue.map((page, index) => {
      const frame = document.createElement("button")
      frame.type = "button"
      frame.className = "segmentation-review_frame"
      frame.dataset.index = index
      frame.setAttribute("aria-label", this.label("page_label", { position: index + 1 }))
      frame.addEventListener("click", () => this.select(index))
      const image = document.createElement("img")
      image.loading = "lazy"
      image.alt = ""
      image.src = this.thumbnailUrlValue.replace("__PAGE__", page.id)
      image.addEventListener("error", () => image.remove(), { once: true })
      frame.append(image)
      const number = document.createElement("span")
      number.textContent = index + 1
      frame.append(number)
      fragment.append(frame)
      return frame
    })
    this.listTarget.append(fragment)
  }

  insertHeader(item) {
    const index = this.indexOf.get(item.page_id)
    if (index === undefined) return

    const header = document.createElement("div")
    header.className = "segmentation-review_work"
    header.innerHTML = `
      <div class="segmentation-review_work-top">
        <strong data-role="number"></strong>
        <span data-role="range" class="fglight"></span>
        <span data-role="badge" class="segmentation-review_badge"></span>
        <button type="button" data-role="merge" class="button outline small"></button>
      </div>
      <label data-role="look" class="segmentation-review_look"></label>
      <div class="segmentation-review_title-row">
        <input type="text" data-role="title" class="segmentation-review_title" maxlength="1028">
        <button type="button" data-role="restore" class="button outline small"></button>
      </div>`
    const input = header.querySelector('[data-role="title"]')
    input.id = `segmentation-title-${item.page_id}`
    header.querySelector('[data-role="look"]').htmlFor = input.id
    input.placeholder = this.label("title_placeholder")
    input.addEventListener("change", () => this.retitle(item.page_id, input.value))
    input.addEventListener("keydown", (event) => { if (event.key === "Enter") input.blur() })
    header.querySelector('[data-role="merge"]').textContent = this.label("merge")
    header.querySelector('[data-role="merge"]').addEventListener("click", () => this.merge(item.page_id))
    header.querySelector('[data-role="restore"]').textContent = this.label("restore")
    header.querySelector('[data-role="restore"]').addEventListener("click", () => {
      const current = this.items.get(item.page_id)
      if (current?.ai_title) this.retitle(item.page_id, current.ai_title)
    })

    this.frames[index].before(header)
    this.headers.set(item.page_id, header)
  }

  removeHeader(pageId) {
    this.headers.get(pageId)?.remove()
    this.headers.delete(pageId)
  }

  // Renumbers the works and redraws each header's range, title and labels, and the counts
  refresh() {
    const starts = this.starts()
    starts.forEach((start, number) => {
      const page = this.pagesValue[start]
      const item = this.items.get(page.id)
      const header = this.headers.get(page.id)
      const last = (starts[number + 1] ?? this.pagesValue.length) - 1
      const look = this.look(item)
      const input = header.querySelector('[data-role="title"]')

      header.querySelector('[data-role="number"]').textContent = this.label("work_label", { number: number + 1 })
      header.querySelector('[data-role="range"]').textContent = start === last
        ? this.label("page_single", { first: start + 1 })
        : this.label("pages_range", { first: start + 1, last: last + 1 })
      header.querySelector('[data-role="badge"]').textContent = item.break_source === "human" ? this.label("added_by_you") : ""
      header.querySelector('[data-role="merge"]').hidden = number === 0
      header.querySelector('[data-role="restore"]').hidden = !item.ai_title || item.title === item.ai_title
      header.querySelector('[data-role="look"]').textContent = look.text
      header.dataset.look = look.key
      if (document.activeElement !== input) input.value = item.title
      input.setAttribute("aria-label", this.label("title_label", { work: number + 1 }))
    })

    const missing = this.missingTitles()
    this.countsTarget.textContent = `${this.label("pages_count", { count: this.pagesValue.length })} · ${this.label("works_count", { count: starts.length })}`
    this.missingTarget.textContent = missing.length ? this.label("missing_titles", { count: missing.length }) : this.label("all_titled")
    this.missingTarget.classList.toggle("is-missing", missing.length > 0)
    this.undoButtonTarget.disabled = this.history.length === 0
    this.createButtonTarget.disabled = this.creating === true
    if (this.selected !== undefined) this.showSelection()
  }

  look(item) {
    if (!item.title) return { key: "needs_title", text: this.label("needs_title") }
    if (item.title_source === "edited") return { key: "edited", text: this.label("edited_by_you") }
    if (item.title_source === "manual") return { key: "manual", text: this.label("added_by_you") }
    return { key: "ai", text: this.label("ai_draft") }
  }

  // Selection and the page on the right

  select(index) {
    if (index < 0 || index >= this.pagesValue.length) return

    this.frames[this.selected]?.classList.remove("is-selected")
    this.frames[this.selected]?.removeAttribute("aria-current")
    this.selected = index
    const frame = this.frames[index]
    frame.classList.add("is-selected")
    frame.setAttribute("aria-current", "true")
    frame.scrollIntoView({ block: "nearest" })
    this.showSelection()
    this.loadDetails(this.pagesValue[index])
    this.rememberPosition(index + 1)
  }

  showSelection() {
    const index = this.selected
    const starts = this.starts()
    const work = this.workAt(index, starts)
    const first = starts[work]
    const last = (starts[work + 1] ?? this.pagesValue.length) - 1

    this.pageLabelTarget.textContent = this.label("page_label", { position: index + 1 })
    this.pageWorkTarget.textContent = this.label("page_in_work", { work: work + 1, page: index - first + 1, pages: last - first + 1 })
    this.splitButtonTarget.hidden = this.items.has(this.pagesValue[index].id)
    this.mergeButtonTarget.hidden = work === 0
  }

  async loadDetails(page) {
    this.imageTarget.removeAttribute("src")
    this.textTarget.textContent = this.label("loading")
    try {
      if (!this.details.has(page.id)) {
        const response = await get(this.pageUrlValue.replace("__PAGE__", page.id), { responseKind: "json" })
        if (!response.ok) throw new Error(response.statusCode)
        this.details.set(page.id, await response.json)
      }
    } catch (_error) {
      if (this.pagesValue[this.selected]?.id === page.id) this.textTarget.textContent = this.label("no_text")
      return
    }
    if (this.pagesValue[this.selected]?.id !== page.id) return

    const details = this.details.get(page.id)
    if (details.image) this.imageTarget.src = details.image
    this.textTarget.textContent = details.text || this.label("no_text")
  }

  rememberPosition(position) {
    clearTimeout(this.positionTimer)
    this.positionTimer = setTimeout(() => {
      patch(this.runUrlValue, { body: { run_id: this.runIdValue, review_position: position }, responseKind: "json" }).catch(() => {})
    }, 1000)
  }

  previous() { this.select(this.selected - 1) }

  next() { this.select(this.selected + 1) }

  splitSelected() { this.split(this.pagesValue[this.selected].id) }

  mergeSelected() {
    const starts = this.starts()
    const start = starts[this.workAt(this.selected, starts)]
    this.merge(this.pagesValue[start].id)
  }

  goToMissing(event) {
    event.preventDefault()
    const missing = this.missingTitles()
    if (!missing.length) return

    const next = missing.find((index) => index > this.selected) ?? missing[0]
    this.select(next)
    this.headers.get(this.pagesValue[next].id)?.querySelector('[data-role="title"]')?.focus()
  }

  keydown(event) {
    if (event.target.closest?.("input, textarea, select")) return

    const key = event.key.toLowerCase()
    if ((event.metaKey || event.ctrlKey) && key === "z") {
      event.preventDefault()
      this.undo()
      return
    }
    if (event.metaKey || event.ctrlKey || event.altKey) return

    if (key === "arrowright") { event.preventDefault(); this.next() }
    else if (key === "arrowleft") { event.preventDefault(); this.previous() }
    else if (key === "s") this.splitSelected()
    else if (key === "m") this.mergeSelected()
  }

  // Changes: each is queued, decides what to send from the state left by the changes before it, is drawn once the
  // server accepts it, and records how to undo it. Each resolves to whether it was saved.

  split(pageId, { title = null, record = true } = {}) {
    return this.change(() => {
      if (this.items.has(pageId) || this.indexOf.get(pageId) === 0) return null

      return {
        send: () => post(this.itemsUrlValue, { body: { run_id: this.runIdValue, page_id: pageId, title }, responseKind: "json" }),
        apply: (data) => {
          this.items.set(pageId, data.item)
          this.insertHeader(data.item)
          if (record) this.remember(() => this.merge(pageId, { record: false }))
        }
      }
    })
  }

  merge(pageId, { record = true } = {}) {
    return this.change(() => {
      const item = this.items.get(pageId)
      if (!item || this.indexOf.get(pageId) === 0) return null

      return {
        send: () => destroy(this.itemUrl(item), { responseKind: "json" }),
        apply: () => {
          this.items.delete(pageId)
          this.removeHeader(pageId)
          if (record) this.remember(() => this.split(pageId, { title: item.title, record: false }))
        }
      }
    })
  }

  retitle(pageId, title, { record = true } = {}) {
    return this.change(() => {
      const item = this.items.get(pageId)
      if (!item || item.title === title.trim()) return null

      const previous = item.title
      return {
        send: () => patch(this.itemUrl(item), { body: { run_id: this.runIdValue, title }, responseKind: "json" }),
        apply: (data) => {
          this.items.set(pageId, data.item)
          if (record) this.remember(() => this.retitle(pageId, previous, { record: false }))
        }
      }
    })
  }

  // Undoes the last change once its reverse is saved; if that fails, the change stays undoable. Changes still
  // being saved (a title saved as its box loses focus to the Undo button) settle first, so the last change is
  // the one undone. The wait is outside the queue: the reverse is queued only once the history is known.
  async undo() {
    if (this.undoing || !this.history.length) return

    this.undoing = true
    let pending
    do {
      pending = this.queue
      await pending
    } while (pending !== this.queue)

    const reverse = this.history[this.history.length - 1]
    const saved = reverse ? await reverse() : false
    if (saved && this.history[this.history.length - 1] === reverse) this.history.pop()
    this.undoing = false
    this.refresh()
  }

  remember(reverse) {
    this.history.push(reverse)
    if (this.history.length > this.constructor.UNDO_LIMIT) this.history.shift()
  }

  // plan() runs when the change's turn comes and returns { send, apply }, or null if there is nothing to do
  change(plan) {
    const result = this.queue.then(async () => {
      const step = plan()
      if (!step) {
        this.refresh()
        return true
      }

      this.statusTarget.textContent = this.label("saving")
      let saved = false
      try {
        const response = await step.send()
        const data = await response.json
        if (!response.ok) throw new Error(data?.error || response.statusCode)

        step.apply(data)
        this.statusTarget.textContent = this.label("saved")
        saved = true
      } catch (error) {
        this.unsavedChanges = true
        this.statusTarget.textContent = this.label("save_failed", { error: error.message })
      }
      this.refresh()
      return saved
    })
    this.queue = result.catch(() => {})
    return result
  }

  // Creating the works: waits for the changes still being saved (a title typed just before is saved as its box
  // loses focus), then asks before submitting, or goes to the first work still without a title. After a change
  // failed to save, the owner reloads first, so the works created are the ones they saw.
  async createWorks(event) {
    event.preventDefault()
    if (this.creating) return

    this.creating = true
    this.refresh()
    await this.queue
    this.creating = false
    this.refresh()

    if (this.unsavedChanges) {
      // What the screen shows may not be what was saved: reloading shows the saved split
      this.statusTarget.textContent = this.label("reload_first")
    } else if (this.missingTitles().length) {
      this.goToMissing(event)
    } else if (window.confirm(this.label("create_confirm", { count: this.starts().length }))) {
      this.creating = true
      this.refresh()
      this.createFormTarget.submit()
    }
  }

  // Helpers

  starts() {
    return [...this.items.keys()].map((pageId) => this.indexOf.get(pageId)).filter((index) => index !== undefined).sort((a, b) => a - b)
  }

  workAt(index, starts) {
    let work = 0
    while (work + 1 < starts.length && starts[work + 1] <= index) work += 1
    return work
  }

  missingTitles() {
    return this.starts().filter((index) => !this.items.get(this.pagesValue[index].id).title)
  }

  itemUrl(item) {
    return `${this.itemsUrlValue}/${item.id}?run_id=${this.runIdValue}`
  }

  label(key, values = {}) {
    return (this.labelsValue[key] || key).replace(/%\{(\w+)\}/g, (_match, name) => values[name] ?? "")
  }
}
