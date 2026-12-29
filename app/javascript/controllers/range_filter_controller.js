import { Controller } from "@hotwired/stimulus"

const ACTIVE_PILL_CLASSES = "rounded-lg px-3.5 py-1.5 text-xs font-semibold transition bg-sky-500 text-slate-950 shadow-sm"
const INACTIVE_PILL_CLASSES = "rounded-lg px-3.5 py-1.5 text-xs font-semibold transition text-slate-400 hover:text-white"

export default class extends Controller {
  static targets = [
    "rangeLink",
    "deviceLink",
    "summaryHeading",
    "summaryCount",
    "summaryFooter",
    "minC",
    "minF",
    "avgC",
    "avgF",
    "maxC",
    "maxF",
    "outageNotice",
    "outageText",
    "chartSubtitle",
    "chartWrapper",
    "loadingIndicator",
    "emptyState",
    "emptyMessage",
    "errorBanner",
    "errorMessage"
  ]

  static values = {
    endpointUrl: { type: String, default: "/chart_data" },
    currentRange: { type: String, default: "24h" },
    deviceId: { type: String, default: "" },
    ttlMs: { type: Number, default: 60000 },
    initialPayload: { type: Object, default: {} }
  }

  connect() {
    this.cache = new Map()
    this.abortController = null

    if (this.hasInitialPayloadValue && this.initialPayloadValue && this.initialPayloadValue.range) {
      this.cache.set(this.initialPayloadValue.range, {
        payload: this.initialPayloadValue,
        fetchedAt: Date.now()
      })
    }
  }

  disconnect() {
    this.cancelInFlight()
  }

  select(event) {
    if (
      event.defaultPrevented ||
      event.button !== 0 ||
      event.metaKey ||
      event.ctrlKey ||
      event.shiftKey ||
      event.altKey
    ) {
      return
    }

    const targetRange = event.currentTarget.dataset.range
    if (!targetRange) return

    event.preventDefault()
    this.hideError()

    const cached = this.cache.get(targetRange)
    const now = Date.now()

    if (cached) {
      this.cancelInFlight()
      this.setLoading(false)
      this.currentRangeValue = targetRange
      this.highlightPill(targetRange)
      this.applyPayload(cached.payload)
      this.syncUrl(targetRange)

      if (now - cached.fetchedAt >= this.ttlMsValue) {
        this.fetchRange(targetRange, { background: true, fallbackRange: targetRange })
      }
      return
    }

    const fallbackRange = this.currentRangeValue
    this.cancelInFlight()
    this.highlightPill(targetRange)
    this.setLoading(true)
    this.fetchRange(targetRange, { background: false, fallbackRange })
  }

  dismissError() {
    this.hideError()
  }

  async fetchRange(targetRange, { background, fallbackRange }) {
    const controller = new AbortController()
    this.abortController = controller

    try {
      const url = this.buildRequestUrl(targetRange)
      const response = await fetch(url, {
        method: "GET",
        headers: { Accept: "application/json" },
        credentials: "same-origin",
        signal: controller.signal
      })

      if (!response.ok) {
        throw new Error(`HTTP ${response.status}`)
      }

      const payload = await response.json()
      const resolvedRange = payload.range || targetRange

      this.cache.set(resolvedRange, {
        payload,
        fetchedAt: Date.now()
      })

      if (this.abortController === controller) {
        this.abortController = null
      }

      if (background) {
        if (this.currentRangeValue === resolvedRange) {
          this.applyPayload(payload)
        }
        return
      }

      this.setLoading(false)
      this.currentRangeValue = resolvedRange
      this.highlightPill(resolvedRange)
      this.applyPayload(payload)
      this.syncUrl(resolvedRange)
    } catch (error) {
      if (error && error.name === "AbortError") {
        return
      }

      if (this.abortController === controller) {
        this.abortController = null
      }

      if (background) {
        return
      }

      this.setLoading(false)
      this.currentRangeValue = fallbackRange
      this.highlightPill(fallbackRange)
      this.showError(`Couldn’t load ${targetRange} chart data. Check your connection and tap again.`)
    }
  }

  buildRequestUrl(range) {
    const origin = (typeof window !== "undefined" && window.location) ? window.location.origin : "http://localhost"
    const url = new URL(this.endpointUrlValue, origin)
    url.searchParams.set("range", range)

    let deviceId = this.deviceIdValue
    if (typeof window !== "undefined" && window.location) {
      const pageParams = new URLSearchParams(window.location.search)
      if (pageParams.get("device_id")) {
        deviceId = pageParams.get("device_id")
      }
    }
    if (deviceId) {
      url.searchParams.set("device_id", deviceId)
    }

    return `${url.pathname}${url.search}`
  }

  applyPayload(payload) {
    if (!payload) return

    const label = payload.label || ""
    const bucketLabel = payload.bucket_label || ""
    const stats = payload.stats || {}

    if (this.hasSummaryHeadingTarget) {
      this.summaryHeadingTarget.textContent = `${label} Summary`
    }
    if (this.hasSummaryCountTarget) {
      const count = typeof stats.count === "number" ? stats.count : 0
      this.summaryCountTarget.textContent = `${count} readings`
    }
    if (this.hasSummaryFooterTarget) {
      this.summaryFooterTarget.textContent = `Aggregated by ${bucketLabel.toLowerCase()}`
    }

    this.updateStatValue("minC", stats.min_c, "°C")
    this.updateStatValue("minF", stats.min_f, "°F")
    this.updateStatValue("avgC", stats.avg_c, "°C")
    this.updateStatValue("avgF", stats.avg_f, "°F")
    this.updateStatValue("maxC", stats.max_c, "°C")
    this.updateStatValue("maxF", stats.max_f, "°F")
    this.updateOutageSummary(stats)

    if (this.hasChartSubtitleTarget) {
      this.chartSubtitleTarget.textContent = `Showing ${label.toLowerCase()} (${bucketLabel.toLowerCase()})`
    }
    if (this.hasEmptyMessageTarget) {
      this.emptyMessageTarget.textContent = `No readings recorded in the ${label.toLowerCase()}.`
    }

    const chartDataC = payload.chart_data_c || {}
    const chartDataF = payload.chart_data_f || {}
    const hasPoints =
      Object.values(chartDataC).some(v => v !== null && v !== undefined) ||
      Object.values(chartDataF).some(v => v !== null && v !== undefined)

    if (hasPoints) {
      if (this.hasEmptyStateTarget) this.emptyStateTarget.classList.add("hidden")
      if (this.hasChartWrapperTarget) this.chartWrapperTarget.classList.remove("hidden")
    } else {
      if (this.hasChartWrapperTarget) this.chartWrapperTarget.classList.add("hidden")
      if (this.hasEmptyStateTarget) this.emptyStateTarget.classList.remove("hidden")
    }

    const unitToggle = this.application.getControllerForElementAndIdentifier(this.element, "unit-toggle")
    if (unitToggle && typeof unitToggle.setChartPayload === "function") {
      unitToggle.setChartPayload({
        chartDataC,
        chartDataF,
        xmin: payload.xmin,
        xmax: payload.xmax
      })
    }
  }

  updateStatValue(targetName, value, suffix) {
    const cap = targetName.charAt(0).toUpperCase() + targetName.slice(1)
    if (!this[`has${cap}Target`]) return

    const el = this[`${targetName}Target`]
    el.textContent = (value !== null && value !== undefined) ? `${Number(value).toFixed(1)}${suffix}` : "—"
  }

  updateOutageSummary(stats) {
    if (!this.hasOutageNoticeTarget || !this.hasOutageTextTarget) return

    const outageCount = typeof stats.outage_count === "number" ? stats.outage_count : 0
    if (outageCount > 0) {
      const noun = outageCount === 1 ? "reading" : "readings"
      const minBattery = (stats.min_outage_battery !== null && stats.min_outage_battery !== undefined)
        ? ` · lowest battery ${stats.min_outage_battery}%`
        : ""
      this.outageTextTarget.textContent = `${outageCount} on-battery ${noun} recorded in this window${minBattery}`
      this.outageNoticeTarget.classList.remove("hidden")
    } else {
      this.outageTextTarget.textContent = ""
      this.outageNoticeTarget.classList.add("hidden")
    }
  }

  highlightPill(activeRange) {
    this.rangeLinkTargets.forEach(link => {
      const isActive = link.dataset.range === activeRange
      link.className = isActive ? ACTIVE_PILL_CLASSES : INACTIVE_PILL_CLASSES
      if (isActive) {
        link.setAttribute("aria-current", "true")
      } else {
        link.removeAttribute("aria-current")
      }
    })
  }

  setLoading(isLoading) {
    if (this.hasChartWrapperTarget) {
      this.chartWrapperTarget.classList.toggle("opacity-50", isLoading)
      this.chartWrapperTarget.classList.toggle("pointer-events-none", isLoading)
    }
    if (this.hasEmptyStateTarget) {
      this.emptyStateTarget.classList.toggle("opacity-50", isLoading)
    }
    if (this.hasLoadingIndicatorTarget) {
      this.loadingIndicatorTarget.classList.toggle("hidden", !isLoading)
    }
  }

  showError(message) {
    if (this.hasErrorMessageTarget) {
      this.errorMessageTarget.textContent = message
    }
    if (this.hasErrorBannerTarget) {
      this.errorBannerTarget.classList.remove("hidden")
    }
  }

  hideError() {
    if (this.hasErrorBannerTarget) {
      this.errorBannerTarget.classList.add("hidden")
    }
  }

  syncUrl(range) {
    if (typeof window === "undefined" || !window.history || !window.location) return

    const url = new URL(window.location.href)
    url.searchParams.set("range", range)
    window.history.replaceState(window.history.state || {}, "", `${url.pathname}${url.search}${url.hash}`)

    this.deviceLinkTargets.forEach(link => {
      try {
        const linkUrl = new URL(link.href, window.location.origin)
        linkUrl.searchParams.set("range", range)
        link.href = `${linkUrl.pathname}${linkUrl.search}${linkUrl.hash}`
      } catch (_) {}
    })
  }

  cancelInFlight() {
    if (this.abortController) {
      this.abortController.abort()
      this.abortController = null
    }
  }
}
