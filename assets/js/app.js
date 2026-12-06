// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/uform"
import topbar from "../vendor/topbar"

// The learner's local calendar date (YYYY-MM-DD). The server plans "today"
// from it (UformWeb.LocalDate) and falls back to UTC without it.
const localDate = () => {
  const d = new Date()
  const pad = n => String(n).padStart(2, "0")
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}

// Plain forms (like "Try the demo") send it too.
const fillLocalDates = () =>
  document.querySelectorAll("input[data-local-date]").forEach(el => { el.value = localDate() })
document.addEventListener("DOMContentLoaded", fillLocalDates)
document.addEventListener("submit", fillLocalDates, true)

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: () => ({_csrf_token: csrfToken, today: localDate()}),
  hooks: {...colocatedHooks},
})

// Show progress bar on live navigation and form submits, in the person's amber
// (--color-primary; the fallback is the same token's value, #a15c00).
const brand = getComputedStyle(document.documentElement).getPropertyValue("--color-primary").trim()
topbar.config({barColors: {0: brand || "#a15c00"}, shadowColor: "rgba(0, 0, 0, .15)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// A control that waits on the server says so: LiveView marks it with a
// loading class (a clicked control, or the button that submits a form), and
// this mirrors that class onto aria-busy for assistive tech. The class also
// shows the button's turning arrow (core_components.ex). Only the submit
// button of a posting form is busy: a form submitted without one marks every
// control, and the other buttons are only locked, not working.
const busy = el =>
  el.classList.contains("phx-click-loading") ||
  (el.classList.contains("phx-submit-loading") && el instanceof HTMLButtonElement && el.type === "submit")
new MutationObserver(records => {
  for (const {target} of records) {
    if (!(target instanceof HTMLElement) || !target.matches("button, a, [role=button]")) continue
    // A busy state the server renders itself (data-busy-server) is its own to set.
    if (target.hasAttribute("data-busy-server")) continue
    const isBusy = busy(target)
    if (isBusy && target.getAttribute("aria-busy") !== "true") target.setAttribute("aria-busy", "true")
    if (!isBusy && target.hasAttribute("aria-busy")) target.removeAttribute("aria-busy")
  }
}).observe(document.documentElement, {subtree: true, attributes: true, attributeFilter: ["class"]})

// The server moves focus when an action replaces the control that had it
// (Mark done, Skip, Undo, skipping a step on the path, removing or adding a
// gap, a wizard step): push_event(socket, "focus", %{to: selector}).
// LiveView dispatches it once the page is patched, so the target exists.
// It waits a frame: after a form submit LiveView gives focus back to the
// control that submitted, even one inside a sheet that is closing, and that
// would otherwise land on <body> once the sheet is gone.
// `if_lost: true` moves focus only when nothing has it (the control that
// had it is gone), and `keep_scroll: true` leaves the page where it is.
// `reveal: selector` then scrolls that element (the focused control's row)
// fully into view, minding the page's scroll padding.
// A selector that doesn't parse moves nothing (querySelector would throw
// inside the frame callback).
const find = selector => {
  try { return document.querySelector(selector) } catch { return null }
}
window.addEventListener("phx:focus", ({detail}) => {
  requestAnimationFrame(() => {
    const target = detail && find(detail.to)
    const lost = !document.activeElement || document.activeElement === document.body
    if (target && (!detail.if_lost || lost)) {
      target.focus({preventScroll: !!detail.keep_scroll})
      const reveal = detail.reveal && find(detail.reveal)
      if (reveal) reveal.scrollIntoView({block: "nearest"})
      // `end: true` puts the caret after the text, so typing continues a draft
      if (detail.end && target.setSelectionRange) {
        const at = target.value.length
        target.setSelectionRange(at, at)
      }
    }
  })
})

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

