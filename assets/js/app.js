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
import {hooks as colocatedHooks} from "phoenix-colocated/scrollcards"
import topbar from "../vendor/topbar"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")

// Swipe droite = su (good), gauche = oublié (again). Actif seulement quand la réponse est visible.
const Hooks = {
  Swipe: {
    mounted() {
      this.startX = null
      this.el.addEventListener("pointerdown", (e) => { this.startX = e.clientX })
      this.el.addEventListener("pointerup", (e) => {
        if (this.startX === null) return
        const dx = e.clientX - this.startX
        this.startX = null
        if (Math.abs(dx) < 70 || this.el.dataset.swipe !== "enabled") return
        this.pushEvent("rate", {rating: dx > 0 ? "good" : "again"})
      })
    }
  },
  // Scroll infini : quand la sentinelle en bas de liste entre à l'écran, demande
  // au serveur les 4 contenus suivants (et recommence tant que la sentinelle reste visible).
  LoadMore: {
    mounted() {
      this.pending = false
      this.visible = false
      this.io = new IntersectionObserver((entries) => {
        for (const entry of entries) {
          this.visible = entry.isIntersecting
          if (this.visible) this.maybeLoad()
        }
      }, {rootMargin: "300px"})
      this.io.observe(this.el)
    },
    maybeLoad(force) {
      if (this.pending || (!force && !this.visible)) return
      this.pending = true
      this.pushEvent("load_more", {}, (reply) => {
        this.pending = false
        if (reply.loaded >= reply.total) return
        // Après le patch DOM : on ne continue que si la sentinelle est
        // réellement encore proche du bas de l'écran (sinon on attend le scroll).
        setTimeout(() => {
          const rect = this.el.getBoundingClientRect()
          const near = rect.top < window.innerHeight + 300 && rect.bottom > -300
          if (near) this.maybeLoad(true)
        }, 50)
      })
    },
    destroyed() {
      if (this.io) this.io.disconnect()
    }
  },
  // Remet le scroll en haut quand on change de pastille (sinon rester en bas
  // de la pastille précédente déclencherait tout de suite le scroll infini).
  ScrollTop: {
    mounted() {
      this.selected = this.el.dataset.selected
    },
    updated() {
      if (this.el.dataset.selected !== this.selected) {
        this.selected = this.el.dataset.selected
        window.scrollTo(0, 0)
      }
    }
  },
  // Signale au serveur si on est sur PC (nouvelle UI) ou mobile.
  Viewport: {
    mounted() {
      this.mq = window.matchMedia("(min-width: 1024px)")
      this.onChange = () => this.pushEvent("viewport", {desktop: this.mq.matches})
      this.onChange()
      if (this.mq.addEventListener) this.mq.addEventListener("change", this.onChange)
      else if (this.mq.addListener) this.mq.addListener(this.onChange)
    },
    destroyed() {
      if (this.mq && this.mq.removeEventListener) this.mq.removeEventListener("change", this.onChange)
      else if (this.mq && this.mq.removeListener) this.mq.removeListener(this.onChange)
    }
  },
  Fullscreen: {
    mounted() {
      this.onClick = () => {
        if (document.fullscreenElement) document.exitFullscreen()
        else document.documentElement.requestFullscreen && document.documentElement.requestFullscreen()
      }
      this.el.addEventListener("click", this.onClick)
    },
    destroyed() {
      this.el.removeEventListener("click", this.onClick)
    }
  },
  DownloadCard: {
    mounted() {
      this.onClick = () => {
        const card = document.querySelector('article[id^="contenu-"]')
        if (!card) return
        const titleEl = card.querySelector("h2")
        const title = titleEl ? titleEl.innerText.trim() : "contenu"
        const text = card.innerText.trim()
        const blob = new Blob([title + "\n\n" + text], {type: "text/plain;charset=utf-8"})
        const url = URL.createObjectURL(blob)
        const a = document.createElement("a")
        a.href = url
        a.download = (title.slice(0, 60).replace(/[^a-z0-9]+/gi, "-").toLowerCase() || "contenu") + ".txt"
        document.body.appendChild(a)
        a.click()
        a.remove()
        URL.revokeObjectURL(url)
      }
      this.el.addEventListener("click", this.onClick)
    },
    destroyed() {
      this.el.removeEventListener("click", this.onClick)
    }
  },
  // Signale au serveur que la carte est visible depuis ~1 s (génération à la demande),
  // et prévient quand elle quitte l'écran (annulation du job encore en attente).
  Need: {
    mounted() {
      this.done = false
      this.timer = null
      if (this.el.dataset.immediate === "true") {
        this.pushNeed()
        return
      }
      this.io = new IntersectionObserver((entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) {
            if (!this.done && !this.timer) {
              this.timer = setTimeout(() => {
                this.timer = null
                this.pushNeed()
              }, 1000)
            }
          } else {
            if (this.timer) {
              clearTimeout(this.timer)
              this.timer = null
            }
            if (this.done) this.pushEvent("leave", {kind: this.el.dataset.kind, id: this.el.dataset.id})
          }
        }
      }, {threshold: 0.5})
      this.io.observe(this.el)
    },
    destroyed() {
      if (this.io) this.io.disconnect()
      if (this.timer) clearTimeout(this.timer)
    },
    pushNeed() {
      if (this.done) return
      this.done = true
      this.pushEvent("need", {kind: this.el.dataset.kind, id: this.el.dataset.id})
    }
  }
}

const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, ...Hooks},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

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


// PWA : enregistre le service worker (coquille hors ligne + cache des assets).
if ("serviceWorker" in navigator) {
  window.addEventListener("load", () => {
    navigator.serviceWorker.register("/sw.js").catch((err) => console.warn("sw:", err))
  })
}
