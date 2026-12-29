module ApplicationHelper
  extend self

  ATLANTIC_TIME_ZONE = "Atlantic Time (Canada)".freeze

  # Full friendly timestamp in Atlantic time (ADT or AST), locked to the time zone when recorded.
  # Example: "Friday October 30, 2026 - 11:50am (ADT)"
  def friendly_timestamp(time)
    return "" if time.blank?

    parsed = time.is_a?(String) ? Time.zone.parse(time) : time
    parsed.in_time_zone(ATLANTIC_TIME_ZONE).strftime("%A %B %-d, %Y - %-l:%M%P (%Z)")
  end
  alias_method :format_timestamp, :friendly_timestamp
  alias_method :atlantic_timestamp, :friendly_timestamp
  alias_method :friendly_date_time, :friendly_timestamp

  # Short friendly timestamp for small spaces in Atlantic time (ADT or AST), locked to the time zone when recorded.
  # Example: "Fri, Oct 30, 2026 - 11:50am"
  def friendly_timestamp_short(time)
    return "" if time.blank?

    parsed = time.is_a?(String) ? Time.zone.parse(time) : time
    parsed.in_time_zone(ATLANTIC_TIME_ZONE).strftime("%a, %b %-d, %Y - %-l:%M%P")
  end
  alias_method :format_timestamp_short, :friendly_timestamp_short
  alias_method :short_timestamp, :friendly_timestamp_short
  alias_method :atlantic_timestamp_short, :friendly_timestamp_short
  alias_method :friendly_date_time_short, :friendly_timestamp_short

  # Relative description for next expected poll time (e.g., "in 56 minutes", "5 minutes overdue").
  def relative_poll_time(time)
    return "" if time.blank?

    target = time.is_a?(String) ? Time.zone.parse(time) : time
    now = Time.current

    if target >= now
      diff_seconds = (target - now).to_i
      if diff_seconds < 60
        "in less than a minute"
      elsif diff_seconds < 3600
        mins = (diff_seconds / 60.0).round
        "in #{mins} #{'minute'.pluralize(mins)}"
      else
        "in #{time_ago_in_words(target)}"
      end
    else
      diff_seconds = (now - target).to_i
      if diff_seconds < 60
        "moments overdue"
      elsif diff_seconds < 3600
        mins = (diff_seconds / 60.0).round
        "#{mins} #{'minute'.pluralize(mins)} overdue"
      else
        "#{time_ago_in_words(target)} overdue"
      end
    end
  end

  # Human-readable gateway phone power & battery label for Device, TelemetryReading, or DevicePhoto.
  # Examples:
  # - AC / full:       "AC Power • 100%"
  # - AC / charging:   "Charging • 78%"
  # - AC / hold:       "AC Power (Hold) • 80%"
  # - Outage (header): "ON BATTERY / POWER OUTAGE • 78%"
  # - Outage (compact):"On Battery • 78%" / "Low Battery • 18%"
  def gateway_power_label(record, compact: false)
    return nil unless record&.power_telemetry_present?

    pct, _is_charging, status = extract_record_power_fields(record)
    pct_suffix = pct.nil? ? "" : " • #{pct}%"

    if record.power_outage?
      prefix = if compact
        record.critical_battery? ? "Low Battery" : "On Battery"
      else
        "ON BATTERY / POWER OUTAGE"
      end
      "#{prefix}#{pct_suffix}"
    elsif status == "charging"
      "Charging#{pct_suffix}"
    elsif status == "not_charging"
      compact ? "AC Hold#{pct_suffix}" : "AC Power (Hold)#{pct_suffix}"
    elsif record.on_ac_power?
      compact ? "AC#{pct_suffix}" : "AC Power#{pct_suffix}"
    else
      "Battery#{pct_suffix}"
    end
  end

  def gateway_power_title(record)
    return "" unless record&.power_telemetry_present?

    pct, _is_charging, status = extract_record_power_fields(record)
    pct_text = pct.nil? ? "unknown battery level" : "#{pct}% battery"

    if record.critical_battery?
      "Critical battery during power outage (#{pct_text}, unplugged)"
    elsif record.power_outage?
      "Gateway phone running on battery — AC power disconnected (#{pct_text})"
    elsif status == "charging"
      "Gateway phone plugged into external AC/USB power and charging (#{pct_text})"
    elsif status == "not_charging"
      "Gateway phone plugged into external AC/USB power; charging paused (#{pct_text})"
    elsif status == "full"
      "Gateway phone plugged into external AC/USB power at full charge (#{pct_text})"
    else
      "Gateway phone connected to external AC/USB power (#{pct_text})"
    end
  end

  def window_outage_summary_text(stats)
    outage_count = stats&.dig(:outage_count).to_i
    return "" if outage_count <= 0

    noun = "reading".pluralize(outage_count)
    min_batt = stats[:min_outage_battery]
    min_suffix = min_batt.nil? ? "" : " · lowest battery #{min_batt}%"
    "#{outage_count} on-battery #{noun} recorded in this window#{min_suffix}"
  end

  private

  def extract_record_power_fields(record)
    if record.respond_to?(:last_battery_percent)
      [ record.last_battery_percent, record.last_is_charging, record.last_charging_status ]
    else
      [ record.battery_percent, record.is_charging, record.charging_status ]
    end
  end
end
