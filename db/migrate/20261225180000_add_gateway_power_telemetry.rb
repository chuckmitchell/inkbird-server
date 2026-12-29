class AddGatewayPowerTelemetry < ActiveRecord::Migration[8.1]
  def change
    add_column :telemetry_readings, :battery_percent, :integer
    add_column :telemetry_readings, :is_charging, :boolean
    add_column :telemetry_readings, :charging_status, :string

    add_column :device_photos, :battery_percent, :integer
    add_column :device_photos, :is_charging, :boolean
    add_column :device_photos, :charging_status, :string

    add_column :devices, :last_battery_percent, :integer
    add_column :devices, :last_is_charging, :boolean
    add_column :devices, :last_charging_status, :string
  end
end
