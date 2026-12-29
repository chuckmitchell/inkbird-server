class Device < ApplicationRecord
  ONLINE_THRESHOLD = 130.minutes
  POLL_GRACE_PERIOD = 15.minutes
  PHOTO_GRACE_PERIOD = 30.minutes

  has_many :telemetry_readings, dependent: :destroy
  has_many :device_photos, dependent: :destroy

  validates :tuya_device_id, presence: true, uniqueness: true
  validates :last_battery_percent,
    numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 },
    allow_nil: true
  validates :last_is_charging, inclusion: { in: [ true, false ] }, allow_nil: true
  validates :last_charging_status, inclusion: { in: GatewayPowerState::VALID_CHARGING_STATUSES }, allow_nil: true

  def to_param
    tuya_device_id
  end

  def power_telemetry_present?
    !last_battery_percent.nil? || !last_is_charging.nil? || last_charging_status.present?
  end

  def power_outage?
    return false unless power_telemetry_present?

    last_is_charging == false || (last_is_charging.nil? && last_charging_status == "discharging")
  end
  alias_method :on_battery?, :power_outage?

  def critical_battery?
    power_outage? && !last_battery_percent.nil? && last_battery_percent <= GatewayPowerState::CRITICAL_BATTERY_THRESHOLD
  end

  def on_ac_power?
    return false unless power_telemetry_present?

    last_is_charging == true ||
      (last_is_charging.nil? && GatewayPowerState::VALID_CHARGING_STATUSES.excluding("discharging").include?(last_charging_status))
  end

  def online?
    return false if last_seen_at.blank?

    if next_poll_at.present? && next_poll_at > last_seen_at
      Time.current <= next_poll_at + POLL_GRACE_PERIOD
    else
      last_seen_at >= ONLINE_THRESHOLD.ago
    end
  end

  def camera_stale?
    return false if next_photo_at.blank?

    Time.current > next_photo_at + PHOTO_GRACE_PERIOD
  end

  def effective_last_temp_f
    last_temp_f.presence || (last_temp_c.present? ? ((last_temp_c * 9.0 / 5.0) + 32.0).round(1) : nil)
  end

  def refresh_cached_state!(reading)
    new_last_seen_at = [ last_seen_at, reading.recorded_at ].compact.max

    if last_seen_at.nil? || reading.recorded_at >= last_seen_at
      attrs = {
        last_seen_at: new_last_seen_at,
        last_temp_c: reading.current_temp_c,
        last_temp_f: reading.current_temp_f,
        last_unit: reading.unit.presence || "C",
        last_relay_state: reading.relay_state
      }
      attrs[:next_poll_at] = reading.next_poll_at if reading.respond_to?(:next_poll_at)
      attrs[:next_photo_at] = reading.next_photo_at if reading.respond_to?(:next_photo_at) && reading.next_photo_at.present?
      if reading.power_telemetry_present?
        attrs[:last_battery_percent] = reading.battery_percent
        attrs[:last_is_charging] = reading.is_charging
        attrs[:last_charging_status] = reading.charging_status
      end
      update!(attrs)
    else
      update!(last_seen_at: new_last_seen_at)
    end
  end

  def record_photo_seen!(recorded_at, current_temp_c: nil, next_photo_at: nil, battery_percent: nil, is_charging: nil, charging_status: nil)
    new_last_seen_at = [ last_seen_at, recorded_at ].compact.max
    attrs = { last_seen_at: new_last_seen_at }
    if last_seen_at.nil? || recorded_at >= last_seen_at
      attrs[:last_temp_c] = current_temp_c if current_temp_c.present?
      if !battery_percent.nil? || !is_charging.nil? || charging_status.present?
        attrs[:last_battery_percent] = battery_percent
        attrs[:last_is_charging] = is_charging
        attrs[:last_charging_status] = charging_status
      end
    end
    if next_photo_at.present?
      attrs[:next_photo_at] = next_photo_at
    end
    update!(attrs)
  end
end
