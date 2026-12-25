require "application_system_test_case"

class DashboardRangeFilterTest < ApplicationSystemTestCase
  test "switching duration updates chart and summary in-place without scrolling to top on mobile" do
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

    visit root_url
    assert_text "Last 24 Hours Summary"
    assert_text "1 readings"

    # Scroll down to the chart range controls on mobile viewport
    execute_script("document.getElementById('chart-heading').scrollIntoView({ behavior: 'instant', block: 'start' })")
    scroll_before = evaluate_script("window.scrollY")
    assert_operator scroll_before, :>, 100

    # Tap 7d and ensure DOM updates in place without resetting scroll
    click_link "7d"

    assert_text "Last 7 Days Summary"
    assert_text "2 readings"
    assert_text "Showing last 7 days (hourly averages)"
    assert_text "10.0°C"
    assert_text "15.0°C"
    assert_text "20.0°C"

    scroll_after = evaluate_script("window.scrollY")
    assert_in_delta scroll_before, scroll_after, 5
    assert_match(/[?&]range=7d/, current_url)

    # Toggling °F after range change updates summary and Chartkick options with 7d series
    click_button "°F"
    assert_text "50.0°F"
    assert_text "59.0°F"
    assert_text "68.0°F"
    assert_equal "°F", evaluate_script("window.Chartkick.charts['temperature-chart'].options.suffix")

    # Re-tapping 24h uses the seeded client-side cache immediately without hitting the network
    execute_script("window.__fetchCalls = 0; const origFetch = window.fetch; window.fetch = (...args) => { window.__fetchCalls++; return origFetch(...args); };")
    click_link "24h"
    assert_text "Last 24 Hours Summary"
    assert_text "1 readings"
    assert_equal 0, evaluate_script("window.__fetchCalls")
    assert_match(/[?&]range=24h/, current_url)

    # Simulated network failure reverts active pill and displays inline error without scrolling
    execute_script("document.getElementById('chart-heading').scrollIntoView({ behavior: 'instant', block: 'start' })")
    scroll_before_error = evaluate_script("window.scrollY")
    execute_script("window.fetch = () => Promise.reject(new TypeError('Failed to fetch'));")
    click_link "90d"
    assert_text "Couldn’t load 90d chart data."
    assert_selector "a[data-range='24h'][aria-current='true']"
    assert_no_selector "a[data-range='90d'][aria-current='true']"
    assert_in_delta scroll_before_error, evaluate_script("window.scrollY"), 5
  end

  test "switching from an empty 24h window to a populated 7d window reveals the chart without reload" do
    device = Device.create!(
      tuya_device_id: "02720007bcddc234ce20",
      name: "Cottage ITC-308"
    )
    old_reading = device.telemetry_readings.create!(
      recorded_at: 3.days.ago,
      unit: "C",
      current_temp_c: 14.5,
      current_temp_f: 58.1,
      relay_state: "idle"
    )
    device.refresh_cached_state!(old_reading)

    visit root_url
    assert_text "No readings recorded in the last 24 hours."
    assert_no_selector "#temperature-chart canvas", visible: true

    click_link "7d"

    assert_text "Last 7 Days Summary"
    assert_text "1 readings"
    assert_no_text "No readings recorded in the"
    assert_selector "#temperature-chart canvas", visible: true
  end
end
