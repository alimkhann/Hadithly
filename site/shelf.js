const books = document.querySelector(".books")
const controls = document.querySelector(".shelf-controls")
const covers = Array.from(books.children)
const [previous, next] = controls.querySelectorAll("button")
const title = controls.querySelector("output")
const reduced = matchMedia("(prefers-reduced-motion: reduce)")
const middle = Math.floor(covers.length / 2)
let current = middle
let drag = null
let width = covers[middle].offsetWidth

function arrange(offset = 0) {
  const count = covers.length
  for (const [index, cover] of covers.entries()) {
    const position = (index - current + middle + count) % count - middle
    const distance = position + offset
    const depth = Math.abs(distance)
    const angle = reduced.matches ? 0 : -Math.sign(distance) * Math.min(48, depth * 29)
    const turn = reduced.matches ? 0 : distance * 3.5
    const x = width * (distance - distance * depth * 0.056)
    const y = width * depth * 0.072
    const scale = Math.max(0.55, 1 - depth * 0.13)
    cover.style.transform = `perspective(${width * 3}px) translate(${x}px, ${y}px) rotateZ(${turn}deg) rotateY(${angle}deg) scale(${scale})`
    cover.style.opacity = Math.max(0, 1 - depth * 0.285)
    cover.style.zIndex = String(Math.round((count - depth) * 10))
  }
}

function move(steps, instant) {
  const origin = current
  current = (current + steps + covers.length) % covers.length
  books.classList.toggle("instant", instant)
  for (const [index, cover] of covers.entries()) {
    const slot = focus => (index - focus + middle + covers.length) % covers.length
    if (Math.abs(slot(origin) - slot(current)) > middle) {
      cover.style.transition = "none"
    }
  }
  arrange()
  title.textContent = covers[current].alt
  requestAnimationFrame(() => requestAnimationFrame(() => {
    for (const cover of covers) cover.style.removeProperty("transition")
  }))
}

previous.addEventListener("click", event => move(-1, !event.detail))
next.addEventListener("click", event => move(1, !event.detail))
books.addEventListener("pointerdown", event => {
  if (drag || !event.isPrimary || event.button !== 0) return
  drag = { id: event.pointerId, x: event.clientX, start: event.timeStamp, cover: event.target }
  books.setPointerCapture(drag.id)
  books.classList.add("dragging")
})
books.addEventListener("pointermove", event => {
  if (event.pointerId !== drag?.id || reduced.matches) return
  arrange(Math.max(-1, Math.min(1, (event.clientX - drag.x) / width)))
})
function settle(event) {
  if (event.pointerId !== drag?.id) return
  const dx = event.clientX - drag.x
  const speed = Math.abs(dx) / Math.max(1, event.timeStamp - drag.start)
  const tap = Math.abs(dx) < 5 && covers.includes(drag.cover)
  const step = tap ? (covers.indexOf(drag.cover) - current + middle + covers.length) % covers.length - middle
    : Math.abs(dx) > width * 0.32 || (Math.abs(dx) > 10 && speed > 0.4) ? -Math.sign(dx) : 0
  drag = null
  books.classList.remove("dragging")
  move(event.type === "pointerup" ? step : 0, false)
}
books.addEventListener("pointerup", settle)
books.addEventListener("lostpointercapture", settle)
books.classList.add("ready")
controls.hidden = false
new ResizeObserver(() => {
  width = covers[middle].offsetWidth
  arrange()
}).observe(covers[middle])
reduced.addEventListener("change", () => arrange())
arrange()
