require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  test "renders empty state when no devices exist" do
    get root_url
    assert_response :success
    assert_select "h1", text: /Cottage ITC-308/
    assert_select "h2", text: /No Thermostat Telemetry Received Yet/
  end

  test "renders device status, online badge, and range filters when readings exist" do
    device = Device.create!(
      tuya_device_id: "02720007bcddc234ce20",
      name: "Cottage ITC-308"
    )
    reading = device.telemetry_readings.create!(
      recorded_at: 2.minutes.ago,
      unit: "C",
      current_temp_c: 21.4,
      current_temp_f: 70.5,
      target_temp_c: 8.0,
      relay_state: "cooling",
      compressor_delay_min: 3,
      high_alarm_limit: 35.0,
      low_alarm_limit: 0.0,
      alarms: { "111" => false, "112" => false, "113" => false }
    )
    device.refresh_cached_state!(reading)

    get root_url
    assert_response :success
    assert_select "span", text: /Online/
    assert_select "p", text: /21\.4°C/
    assert_select "a", text: "24h"
    assert_select "a", text: "7d"
    assert_select "a", text: "30d"
    assert_select "a", text: "90d"

    get root_url(range: "7d")
    assert_response :success
    assert_select "h2", text: /Last 7 Days Summary/
    assert_select "p", text: /Showing last 7 days \(hourly averages\)/

    get root_url(range: "30d")
    assert_response :success
    assert_select "h2", text: /Last 30 Days Summary/
    assert_select "p", text: /Showing last 30 days \(6-hour averages\)/

    get root_url(range: "90d")
    assert_response :success
    assert_select "h2", text: /Last 90 Days Summary/
    assert_select "p", text: /Showing last 90 days \(12-hour averages\)/
  end

  test "renders latest photo and recent captures on the dashboard" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")

    photo1 = device.device_photos.create!(
      recorded_at: 2.hours.ago,
      lens: "REAR_WIDE",
      width: 1280,
      height: 960,
      current_temp_c: 24.5,
      file_path: "02720007bcddc234ce20/2026-10-29/photo1.jpg",
      byte_size: 1024
    )
    photo2 = device.device_photos.create!(
      recorded_at: 1.hour.ago,
      lens: "REAR_WIDE",
      width: 1280,
      height: 960,
      current_temp_c: 29.0,
      file_path: "02720007bcddc234ce20/2026-10-29/photo2.jpg",
      byte_size: 1024
    )

    get root_url
    assert_response :success
    assert_select "h2", text: "Latest Cottage Photo"
    assert_select "img[src='#{photo_path(photo2)}']"
    assert_select "img[src='#{photo_path(photo1)}']"
    assert_select "span", text: "29.0°C"
    assert_select "a[href=?]", device_photos_path(device), text: /View all photos/
    assert_select "a[href=?]", device_photos_path(device), text: /View all captures/
  end

  test "renders unit toggle in title bar with Celsius default and removes parenthesis around Fahrenheit" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    reading = device.telemetry_readings.create!(
      recorded_at: 1.minute.ago,
      unit: "C",
      current_temp_c: 22.0,
      current_temp_f: 71.6,
      relay_state: "cooling"
    )
    device.refresh_cached_state!(reading)

    get root_url
    assert_response :success

    # Toggle buttons exist in title bar
    assert_select "button[data-unit='C'][aria-pressed='true']", text: "°C"
    assert_select "button[data-unit='F'][aria-pressed='false']", text: "°F"

    # Freezing line is disabled when showing Celsius
    assert_match(/"freezingLine":\{"enabled":false,"value":32,"color":"#ef4444","lineWidth":1\}/, response.body)

    # Current temperature shows 22.0°C and does NOT contain parenthesis with Fahrenheit
    assert_select "p", text: /22\.0°C/
    assert_select "p", text: /\(71\.6°F\)/, count: 0

    # Data table retains both units
    assert_select "th", text: "Temp (°C)"
    assert_select "th", text: "Temp (°F)"
    assert_select "td", text: "22.0°C"
    assert_select "td", text: "71.6°F"
  end

  test "remembers preferred unit when cookie is set to Fahrenheit" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    reading = device.telemetry_readings.create!(
      recorded_at: 1.minute.ago,
      unit: "C",
      current_temp_c: 20.0,
      current_temp_f: 68.0,
      relay_state: "cooling"
    )
    device.refresh_cached_state!(reading)

    cookies[:inkbird_temp_unit] = "F"
    get root_url
    assert_response :success

    # Toggle button for Fahrenheit is active
    assert_select "button[data-unit='F'][aria-pressed='true']", text: "°F"
    assert_select "button[data-unit='C'][aria-pressed='false']", text: "°C"

    # Freezing line at 32°F is enabled when showing Fahrenheit
    assert_match(/"freezingLine":\{"enabled":true,"value":32,"color":"#ef4444","lineWidth":1\}/, response.body)

    # Current temperature shows 68.0°F without parenthesis
    assert_select "p", text: /68\.0°F/
    assert_select "p", text: /\(68\.0°F\)/, count: 0

    # Data table still retains both units
    assert_select "th", text: "Temp (°C)"
    assert_select "th", text: "Temp (°F)"
  end

  test "renders friendly timestamps in Atlantic time locked to when recorded" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    recorded_time = Time.utc(2026, 10, 30, 14, 50, 0) # 11:50am ADT
    reading = device.telemetry_readings.create!(
      recorded_at: recorded_time,
      unit: "C",
      current_temp_c: 21.0,
      current_temp_f: 69.8,
      relay_state: "idle"
    )
    device.refresh_cached_state!(reading)

    photo1 = device.device_photos.create!(
      recorded_at: recorded_time,
      lens: "REAR_WIDE",
      width: 1280,
      height: 960,
      current_temp_c: 21.0,
      file_path: "02720007bcddc234ce20/2026-10-30/photo1.jpg",
      byte_size: 1024
    )

    photo2 = device.device_photos.create!(
      recorded_at: recorded_time - 10.minutes,
      lens: "REAR_WIDE",
      width: 1280,
      height: 960,
      current_temp_c: 20.8,
      file_path: "02720007bcddc234ce20/2026-10-30/photo2.jpg",
      byte_size: 1024
    )

    get root_url
    assert_response :success

    # Header time element has friendly timestamp hover title, and reading table displays it in body
    assert_select "p time[title=?]", "Friday October 30, 2026 - 11:50am (ADT)"
    assert_select "td", text: "Friday October 30, 2026 - 11:50am (ADT)"

    # Table header is "Timestamp" instead of "Timestamp (UTC)"
    assert_select "th", text: "Timestamp"
    assert_select "th", text: /UTC/, count: 0

    # Recent capture thumbnail uses compact format for small spaces
    assert_select "div", text: "Fri, Oct 30, 2026 - 11:40am"
  end

  test "renders Last seen and Next Expected with friendly timestamp title hovers" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    recorded_time = 8.minutes.ago
    next_poll_time = 56.minutes.from_now
    reading = device.telemetry_readings.create!(
      recorded_at: recorded_time,
      next_poll_at: next_poll_time,
      unit: "C",
      current_temp_c: 21.0,
      current_temp_f: 69.8,
      relay_state: "cooling"
    )
    device.refresh_cached_state!(reading)

    get root_url
    assert_response :success

    assert_select "p", text: /Last seen 8 minutes ago/
    assert_select "p", text: /Next Expected in 56 minutes/
    assert_select "p time[title=?]", ApplicationHelper.friendly_timestamp(recorded_time)
    assert_select "p time[title=?]", ApplicationHelper.friendly_timestamp(next_poll_time)
  end

  test "renders next expected photo capture time and overdue badge when appropriate" do
    device = Device.create!(
      tuya_device_id: "02720007bcddc234ce20",
      name: "Cottage ITC-308",
      next_photo_at: 45.minutes.from_now
    )
    photo = device.device_photos.create!(
      recorded_at: 10.minutes.ago,
      lens: "REAR_WIDE",
      width: 1280,
      height: 960,
      current_temp_c: 21.0,
      file_path: "02720007bcddc234ce20/2026-10-30/photo.jpg",
      byte_size: 1024
    )

    get root_url
    assert_response :success
    assert_select "p", text: /Next capture expected in 45 minutes/
    assert_select "span", text: "Overdue", count: 0

    # Overdue camera: past grace period
    device.update!(next_photo_at: 40.minutes.ago)
    get root_url
    assert_response :success
    assert_select "p", text: /Next capture expected 40 minutes overdue/
    assert_select "span", text: "Overdue"
  end

  test "displays outdoor weather snapshot when available" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    reading = device.telemetry_readings.create!(
      recorded_at: 1.minute.ago,
      unit: "C",
      current_temp_c: 21.0,
      current_temp_f: 69.8,
      relay_state: "idle"
    )
    device.refresh_cached_state!(reading)

    fake_weather = {
      location_name: "Lunenburg, NS",
      forecast_url: "https://weather.gc.ca/en/location/index.html?coords=44.3769,-64.3188",
      fetched_at: Time.current.iso8601,
      is_day: true,
      condition_label: "Partly cloudy",
      icon_key: "partly-cloudy-day",
      temp_c: 12.4,
      temp_f: 54.3,
      high_c: 15.0,
      high_f: 59.0,
      low_c: 6.2,
      low_f: 43.2,
      wind_speed_kmh: 18,
      wind_direction_cardinal: "NW"
    }.with_indifferent_access

    Rails.cache.write(WeatherForecast::CACHE_KEY, fake_weather)

    get root_url
    assert_response :success

    assert_select "header span", text: /Lunenburg, NS/
    assert_select "a[href='https://weather.gc.ca/en/location/index.html?coords=44.3769,-64.3188'][target='_blank']"
    assert_select "div", text: /Partly cloudy/
    assert_select "div", text: /18 km\/h NW/
    assert_select "div", text: /H: 15\.0°C · L: 6\.2°C/
  end

  test "chart_data endpoint returns range series and summary stats as JSON" do
    device = Device.create!(
      tuya_device_id: "02720007bcddc234ce20",
      name: "Cottage ITC-308"
    )
    device.telemetry_readings.create!(
      recorded_at: 3.days.ago,
      unit: "C",
      current_temp_c: 10.0,
      current_temp_f: 50.0,
      relay_state: "idle"
    )
    recent = device.telemetry_readings.create!(
      recorded_at: 2.hours.ago,
      unit: "C",
      current_temp_c: 20.0,
      current_temp_f: 68.0,
      relay_state: "cooling"
    )
    device.refresh_cached_state!(recent)

    # 24h range includes only the 2-hours-ago reading
    get chart_data_url(range: "24h")
    assert_response :success
    assert_equal "application/json", response.media_type

    json_24h = JSON.parse(response.body)
    assert_equal "24h", json_24h["range"]
    assert_equal "Last 24 Hours", json_24h["label"]
    assert_equal "5-minute averages", json_24h["bucket_label"]
    assert_equal 1, json_24h.dig("stats", "count")
    assert_in_delta 20.0, json_24h.dig("stats", "min_c"), 0.01
    assert_in_delta 20.0, json_24h.dig("stats", "max_c"), 0.01
    assert_in_delta 68.0, json_24h.dig("stats", "avg_f"), 0.01
    assert_equal 1, json_24h["chart_data_c"].size
    assert_equal 1, json_24h["chart_data_f"].size
    assert json_24h["xmin"].present?
    assert json_24h["xmax"].present?

    # 7d range includes both the 3-days-ago and 2-hours-ago readings
    get chart_data_url(range: "7d", device_id: device.tuya_device_id)
    assert_response :success

    json_7d = JSON.parse(response.body)
    assert_equal "7d", json_7d["range"]
    assert_equal "Last 7 Days", json_7d["label"]
    assert_equal "Hourly averages", json_7d["bucket_label"]
    assert_equal 2, json_7d.dig("stats", "count")
    assert_in_delta 10.0, json_7d.dig("stats", "min_c"), 0.01
    assert_in_delta 20.0, json_7d.dig("stats", "max_c"), 0.01
    assert_in_delta 15.0, json_7d.dig("stats", "avg_c"), 0.01
    assert_in_delta 50.0, json_7d.dig("stats", "min_f"), 0.01
    assert_in_delta 68.0, json_7d.dig("stats", "max_f"), 0.01
    assert_in_delta 59.0, json_7d.dig("stats", "avg_f"), 0.01
    assert_equal 2, json_7d["chart_data_c"].size

    # Unknown range falls back cleanly to 24h
    get chart_data_url(range: "invalid")
    assert_response :success
    assert_equal "24h", JSON.parse(response.body)["range"]
  end

  test "chart_data endpoint derives fahrenheit series and stats when current_temp_f is nil" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    device.telemetry_readings.create!(
      recorded_at: 30.minutes.ago,
      unit: "C",
      current_temp_c: 0.0,
      current_temp_f: nil,
      relay_state: "idle"
    )

    get chart_data_url(range: "24h")
    assert_response :success

    payload = JSON.parse(response.body)
    assert_in_delta 32.0, payload.dig("stats", "min_f"), 0.01
    assert_in_delta 32.0, payload.dig("stats", "max_f"), 0.01
    assert_in_delta 32.0, payload.dig("stats", "avg_f"), 0.01
    assert_in_delta 32.0, payload["chart_data_f"].values.first, 0.01
  end

  test "chart_data endpoint handles empty database cleanly" do
    get chart_data_url(range: "30d")
    assert_response :success

    payload = JSON.parse(response.body)
    assert_equal "30d", payload["range"]
    assert_equal 0, payload.dig("stats", "count")
    assert_nil payload.dig("stats", "min_c")
    assert_equal({}, payload["chart_data_c"])
    assert_equal({}, payload["chart_data_f"])
  end

  test "dashboard renders Stimulus range-filter controller wiring and keeps chart container mounted when 24h is empty" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    old_reading = device.telemetry_readings.create!(
      recorded_at: 3.days.ago,
      unit: "C",
      current_temp_c: 14.5,
      current_temp_f: 58.1,
      relay_state: "idle"
    )
    device.refresh_cached_state!(old_reading)

    get root_url
    assert_response :success

    assert_select "[data-controller~='range-filter'][data-range-filter-endpoint-url-value='#{chart_data_path}']"
    assert_select "a[data-range='24h'][aria-current='true']"
    assert_select "a[data-range='7d'][data-action='click->range-filter#select']"
    # Chart wrapper is mounted (hidden) alongside visible empty state so switching 24h -> 7d works without reload
    assert_select "[data-range-filter-target='chartWrapper'].hidden #temperature-chart"
    assert_select "[data-range-filter-target='emptyState']:not(.hidden)"
  end

  test "renders subtle AC power and charging badges without outage banner when is_charging is true" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")
    reading = device.telemetry_readings.create!(
      recorded_at: 2.minutes.ago,
      unit: "C",
      current_temp_c: 21.0,
      current_temp_f: 69.8,
      relay_state: "idle",
      battery_percent: 78,
      is_charging: true,
      charging_status: "charging"
    )
    device.refresh_cached_state!(reading)

    get root_url
    assert_response :success
    assert_select "[data-testid='gateway-power-badge']", text: /Charging • 78%/
    assert_select "[data-testid='power-outage-banner']", count: 0
    assert_select "th", text: "Gateway Power"
    assert_select "td span", text: /Charging • 78%/

    # Update to full AC Power at 100%
    full_reading = device.telemetry_readings.create!(
      recorded_at: 1.minute.ago,
      unit: "C",
      current_temp_c: 21.2,
      current_temp_f: 70.2,
      relay_state: "idle",
      battery_percent: 100,
      is_charging: true,
      charging_status: "full"
    )
    device.refresh_cached_state!(full_reading)

    get root_url
    assert_response :success
    assert_select "[data-testid='gateway-power-badge']", text: /AC Power • 100%/
    assert_select "[data-testid='power-outage-banner']", count: 0
  end

  test "renders prominent power outage warning banner when is_charging is false and escalates at <= 25 percent" do
    device = Device.create!(tuya_device_id: "02720007bcddc234ce20", name: "Cottage ITC-308")

    # Legacy reading without power fields renders placeholder in history table cleanly
    device.telemetry_readings.create!(
      recorded_at: 20.minutes.ago,
      unit: "C",
      current_temp_c: 20.5,
      current_temp_f: 68.9,
      relay_state: "idle"
    )

    outage_reading = device.telemetry_readings.create!(
      recorded_at: 5.minutes.ago,
      unit: "C",
      current_temp_c: 20.2,
      current_temp_f: 68.4,
      relay_state: "idle",
      battery_percent: 78,
      is_charging: false,
      charging_status: "discharging"
    )
    device.refresh_cached_state!(outage_reading)

    get root_url
    assert_response :success
    assert_select "[data-testid='gateway-power-badge']", text: /ON BATTERY \/ POWER OUTAGE • 78%/
    assert_select "[data-testid='power-outage-banner'][data-urgency='warning']", text: /ON BATTERY \/ POWER OUTAGE • 78%/
    assert_select "[data-range-filter-target='outageText']", text: /1 on-battery reading recorded in this window · lowest battery 78%/
    assert_select "td span", text: /On Battery • 78%/
    assert_select "td span", text: "—"

    # Escalated critical battery urgency at <= 25%
    critical_reading = device.telemetry_readings.create!(
      recorded_at: 1.minute.ago,
      unit: "C",
      current_temp_c: 19.8,
      current_temp_f: 67.6,
      relay_state: "idle",
      battery_percent: 25,
      is_charging: false,
      charging_status: "discharging"
    )
    device.refresh_cached_state!(critical_reading)

    get root_url
    assert_response :success
    assert_select "[data-testid='gateway-power-badge']", text: /ON BATTERY \/ POWER OUTAGE • 25%/
    assert_select "[data-testid='power-outage-banner'][data-urgency='critical']", text: /Critical Battery/
    assert_select "[data-testid='power-outage-banner'][data-urgency='critical']", text: /ON BATTERY \/ POWER OUTAGE • 25%/
    assert_select "[data-range-filter-target='outageText']", text: /2 on-battery readings recorded in this window · lowest battery 25%/
    assert_select "td span", text: /Low Battery • 25%/

    # chart_data JSON endpoint includes window outage stats
    get chart_data_url(range: "24h")
    assert_response :success
    stats = JSON.parse(response.body)["stats"]
    assert_equal 2, stats["outage_count"]
    assert_equal 25, stats["min_outage_battery"]
  end
end
