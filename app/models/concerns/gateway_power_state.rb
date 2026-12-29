module GatewayPowerState
  extend ActiveSupport::Concern

  VALID_CHARGING_STATUSES = %w[charging full not_charging discharging].freeze
  CRITICAL_BATTERY_THRESHOLD = 25

  included do
    validates :battery_percent,
      numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 },
      allow_nil: true
    validates :is_charging, inclusion: { in: [ true, false ] }, allow_nil: true
    validates :charging_status, inclusion: { in: VALID_CHARGING_STATUSES }, allow_nil: true
  end

  def power_telemetry_present?
    !power_battery_percent.nil? || !power_is_charging.nil? || power_charging_status.present?
  end

  def power_outage?
    return false unless power_telemetry_present?

    power_is_charging == false || (power_is_charging.nil? && power_charging_status == "discharging")
  end
  alias_method :on_battery?, :power_outage?

  def critical_battery?
    power_outage? && !power_battery_percent.nil? && power_battery_percent <= CRITICAL_BATTERY_THRESHOLD
  end

  def on_ac_power?
    return false unless power_telemetry_present?

    power_is_charging == true || (power_is_charging.nil? && VALID_CHARGING_STATUSES.excluding("discharging").include?(power_charging_status))
  end

  private

  def power_battery_percent
    battery_percent
  end

  def power_is_charging
    is_charging
  end

  def power_charging_status
    charging_status
  end
end
