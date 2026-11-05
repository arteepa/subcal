// Hooks used by the public calendar page.

// Copies `data-text` to the clipboard and briefly swaps the label.
const CopyToClipboard = {
  mounted() {
    this.el.addEventListener("click", async (e) => {
      e.preventDefault()
      const text = this.el.dataset.text
      try {
        await navigator.clipboard.writeText(text)
        const original = this.el.innerHTML
        this.el.innerHTML = this.el.dataset.copiedLabel || "¡Copiado!"
        this.el.classList.add("btn-success")
        setTimeout(() => {
          this.el.innerHTML = original
          this.el.classList.remove("btn-success")
        }, 1600)
      } catch (_err) {
        window.prompt("Copia este link:", text)
      }
    })
  },
}

// One-tap subscribe: opens the native calendar app where the platform supports
// it, then shows the instructions modal as a fallback.
const SmartSubscribe = {
  mounted() {
    this.el.addEventListener("click", (e) => {
      e.preventDefault()
      const {webcal, google} = this.el.dataset
      const ua = navigator.userAgent || ""
      const apple = /iPad|iPhone|iPod|Macintosh/.test(ua)
      const android = /Android/.test(ua)

      this.pushEvent("open_subscribe", {})

      if (apple && webcal) {
        window.location.href = webcal
      } else if (android && google) {
        window.open(google, "_blank", "noopener")
      }
    })
  },
}

export default {CopyToClipboard, SmartSubscribe}
