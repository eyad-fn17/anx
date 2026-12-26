// Pinch to change the text size; swipe along the left edge to dim the page.
export const setGestures = (doc, send) => {
  const win = doc.defaultView
  let pinch = null
  let edge = null
  const distance = t =>
    Math.hypot(t[0].screenX - t[1].screenX, t[0].screenY - t[1].screenY)
  // keep these gestures away from page turning
  const block = e => {
    e.preventDefault()
    e.stopImmediatePropagation()
  }
  const options = { capture: true, passive: false }

  win.addEventListener('touchstart', e => {
    const t = e.touches
    edge = null
    if (t.length === 2) pinch = { start: distance(t), end: distance(t) }
    else if (t.length === 1 && t[0].screenX < 28)
      edge = { x: t[0].screenX, y: t[0].screenY, last: t[0].screenY }
  }, options)

  win.addEventListener('touchmove', e => {
    const t = e.touches
    if (pinch) {
      if (t.length === 2) pinch.end = distance(t)
      return block(e)
    }
    if (!edge) return
    const dx = Math.abs(t[0].screenX - edge.x)
    const dy = Math.abs(t[0].screenY - edge.y)
    edge.active ||= dy > 10 && dy > dx
    if (!edge.active) return
    send('onBrightnessSwipe', (t[0].screenY - edge.last) / win.screen.height)
    edge.last = t[0].screenY
    block(e)
  }, options)

  const end = e => {
    if (pinch && !pinch.sent && e.touches.length < 2) {
      pinch.sent = true
      const scale = pinch.end / pinch.start
      if (Math.abs(scale - 1) > 0.1) send('onPinch', scale)
    }
    if (!e.touches.length) pinch = edge = null
  }
  win.addEventListener('touchend', end, options)
  win.addEventListener('touchcancel', end, options)
}
