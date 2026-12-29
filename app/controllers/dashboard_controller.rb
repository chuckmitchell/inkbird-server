class DashboardController < ApplicationController
  VALID_RANGES = {
    "24h" => { duration: 24.hours, label: "Last 24 Hours", bucket_label: "5-minute averages" },
    "7d"  => { duration: 7.days,   label: "Last 7 Days",   bucket_label: "Hourly averages" },
    "30d" => { duration: 30.days,  label: "Last 30 Days",  bucket_label: "6-hour averages" },
    "90d" => { duration: 90.days,  label: "Last 90 Days",  bucket_label: "12-hour averages" }
  }.freeze

  def show
    @devices = Device.order(last_seen_at: :desc, created_at: :asc)
    @device = find_selected_device(@devices)
    @unit = determine_unit

    load_range_and_stats(@device)

    if @device
      @chart_data = (@unit == "F") ? @chart_data_f : @chart_data_c
      @latest_reading = @device.telemetry_readings.recent_first.first
      @recent_readings = @device.telemetry_readings.recent_first.limit(12)
      @latest_photo = @device.device_photos.recent_first.first
      @recent_photos = @device.device_photos.recent_first.offset(1).limit(6)
    else
      @chart_data = {}
      @latest_reading = nil
      @recent_readings = []
      @latest_photo = nil
      @recent_photos = []
    end

    @weather = WeatherForecast.current
  end

  def chart_data
    device = find_selected_device(Device.order(last_seen_at: :desc, created_at: :asc))
    load_range_and_stats(device)

    render json: range_payload
  end

  private

  def find_selected_device(scope)
    if params[:device_id].present?
      scope.find_by(tuya_device_id: params[:device_id]) || scope.first
    else
      scope.first
    end
  end

  def load_range_and_stats(device)
    @range = VALID_RANGES.key?(params[:range]) ? params[:range] : "24h"
    @range_meta = VALID_RANGES[@range]
    @window_end = Time.current
    @window_start = @window_end - @range_meta[:duration]

    if device
      readings_in_window = device.telemetry_readings.since(@window_start)

      @chart_data_c = build_chart_data(readings_in_window, @range, :current_temp_c)
      @chart_data_f = build_chart_data(readings_in_window, @range, :current_temp_f)
      if @chart_data_f.values.all?(&:nil?) && @chart_data_c.values.any?(&:present?)
        @chart_data_f = @chart_data_c.transform_values { |c| c ? ((c * 9.0 / 5.0) + 32.0).round(1) : nil }
      end

      raw_count, raw_min_c, raw_max_c, raw_avg_c, raw_min_f, raw_max_f, raw_avg_f, raw_outage_count, raw_min_outage_battery = readings_in_window.pick(
        Arel.sql(
          "COUNT(*), MIN(current_temp_c), MAX(current_temp_c), AVG(current_temp_c), " \
          "MIN(current_temp_f), MAX(current_temp_f), AVG(current_temp_f), " \
          "SUM(CASE WHEN is_charging = 0 OR (is_charging IS NULL AND charging_status = 'discharging') THEN 1 ELSE 0 END), " \
          "MIN(CASE WHEN is_charging = 0 OR (is_charging IS NULL AND charging_status = 'discharging') THEN battery_percent ELSE NULL END)"
        )
      )

      min_c = raw_min_c&.to_f&.round(1)
      max_c = raw_max_c&.to_f&.round(1)
      avg_c = raw_avg_c&.to_f&.round(1)

      min_f = raw_min_f&.to_f&.round(1) || (min_c ? ((min_c * 9.0 / 5.0) + 32.0).round(1) : nil)
      max_f = raw_max_f&.to_f&.round(1) || (max_c ? ((max_c * 9.0 / 5.0) + 32.0).round(1) : nil)
      avg_f = raw_avg_f&.to_f&.round(1) || (avg_c ? ((avg_c * 9.0 / 5.0) + 32.0).round(1) : nil)

      @stats = {
        min_c: min_c,
        max_c: max_c,
        avg_c: avg_c,
        min_f: min_f,
        max_f: max_f,
        avg_f: avg_f,
        count: raw_count.to_i,
        outage_count: raw_outage_count.to_i,
        min_outage_battery: raw_min_outage_battery&.to_i
      }
    else
      @chart_data_c = {}
      @chart_data_f = {}
      @stats = {
        min_c: nil,
        max_c: nil,
        avg_c: nil,
        min_f: nil,
        max_f: nil,
        avg_f: nil,
        count: 0,
        outage_count: 0,
        min_outage_battery: nil
      }
    end

    @range_payload = range_payload
  end

  def range_payload
    {
      range: @range,
      label: @range_meta[:label],
      bucket_label: @range_meta[:bucket_label],
      xmin: @window_start.iso8601,
      xmax: @window_end.iso8601,
      chart_data_c: @chart_data_c,
      chart_data_f: @chart_data_f,
      stats: @stats
    }
  end

  def determine_unit
    raw = (params[:unit].presence || cookies[:inkbird_temp_unit]).to_s.upcase
    raw == "F" ? "F" : "C"
  end

  def build_chart_data(scope, range, column = :current_temp_c)
    grouped = case range
    when "7d"
      scope.group_by_hour(:recorded_at, series: false).average(column)
    when "30d"
      scope.group_by_minute(:recorded_at, n: 360, series: false).average(column)
    when "90d"
      scope.group_by_minute(:recorded_at, n: 720, series: false).average(column)
    else
      scope.group_by_minute(:recorded_at, n: 5, series: false).average(column)
    end

    grouped.transform_values { |val| val&.round(1) }
  end
end
