require "test_helper"
require "base64"

module Api
  module V1
    class PhotosControllerTest < ActionDispatch::IntegrationTest
      VALID_TOKEN = "test-secret-ingest-token-12345"
      SAMPLE_JPEG_BYTES = "\xFF\xD8\xFF\xE0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xFF\xD9".b.freeze

      setup do
        @original_token = ENV["INGEST_BEARER_TOKEN"]
        ENV["INGEST_BEARER_TOKEN"] = VALID_TOKEN

        @valid_payload = {
          device_id: "02720007bcddc234ce20",
          timestamp_utc: "2026-10-29T16:15:00Z",
          lens: "REAR_WIDE",
          width: 1280,
          height: 960,
          current_temp_c: 29.0,
          image_base64: Base64.strict_encode64(SAMPLE_JPEG_BYTES)
        }
      end

      teardown do
        ENV["INGEST_BEARER_TOKEN"] = @original_token
        FileUtils.rm_rf(DevicePhoto.storage_root)
      end

      test "returns 401 unauthorized when bearer token is missing or invalid" do
        post api_v1_photos_url, params: @valid_payload, as: :json
        assert_response :unauthorized

        post api_v1_photos_url,
          params: @valid_payload,
          headers: { "Authorization" => "Bearer wrong-token" },
          as: :json
        assert_response :unauthorized
      end

      test "returns 500 when INGEST_BEARER_TOKEN is not configured" do
        ENV["INGEST_BEARER_TOKEN"] = ""

        post api_v1_photos_url,
          params: @valid_payload,
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json
        assert_response :internal_server_error
      end

      test "creates device and photo on valid payload and handles retries idempotently" do
        assert_difference [ "Device.count", "DevicePhoto.count" ], 1 do
          post api_v1_photos_url,
            params: @valid_payload,
            headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
            as: :json
        end

        assert_response :created
        body = JSON.parse(response.body)
        assert_equal "ok", body["status"]
        assert_not_nil body["photo_id"]

        photo = DevicePhoto.find(body["photo_id"])
        assert_equal "REAR_WIDE", photo.lens
        assert_equal 1280, photo.width
        assert_equal 960, photo.height
        assert_in_delta 29.0, photo.current_temp_c, 0.01
        assert_equal SAMPLE_JPEG_BYTES.bytesize, photo.byte_size
        assert photo.file_exists?
        assert_equal SAMPLE_JPEG_BYTES, File.binread(photo.absolute_file_path)

        device = Device.find_by!(tuya_device_id: "02720007bcddc234ce20")
        assert_equal Time.utc(2026, 10, 29, 16, 15, 0), device.last_seen_at

        # Retry identical submission
        assert_no_difference [ "Device.count", "DevicePhoto.count" ] do
          post api_v1_photos_url,
            params: @valid_payload,
            headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
            as: :json
        end

        assert_response :ok
        retry_body = JSON.parse(response.body)
        assert_equal photo.id, retry_body["photo_id"]
      end

      test "accepts singular /api/v1/photo endpoint" do
        assert_difference [ "Device.count", "DevicePhoto.count" ], 1 do
          post "/api/v1/photo",
            params: @valid_payload,
            headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
            as: :json
        end

        assert_response :created
        body = JSON.parse(response.body)
        assert_equal "ok", body["status"]
        assert_not_nil body["photo_id"]
      end

      test "returns 422 when required fields are missing or image_base64 is not a valid JPEG" do
        post api_v1_photos_url,
          params: @valid_payload.except(:device_id),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json
        assert_response :unprocessable_entity

        post api_v1_photos_url,
          params: @valid_payload.merge(timestamp_utc: "invalid-date"),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json
        assert_response :unprocessable_entity

        post api_v1_photos_url,
          params: @valid_payload.merge(image_base64: Base64.strict_encode64("not a jpeg")),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json
        assert_response :unprocessable_entity

        post api_v1_photos_url,
          params: @valid_payload.merge(next_photo_utc: "invalid-iso-timestamp"),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json
        assert_response :unprocessable_entity
        body = JSON.parse(response.body)
        assert_equal "next_photo_utc must be a valid ISO-8601 timestamp", body["error"]
      end

      test "persists next_photo_utc when provided" do
        payload = @valid_payload.merge(
          device_id: "dev-photo-next-1",
          next_photo_utc: "2026-10-30T19:56:28Z"
        )

        assert_difference [ "Device.count", "DevicePhoto.count" ], 1 do
          post api_v1_photos_url,
            params: payload,
            headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
            as: :json
        end

        assert_response :created
        body = JSON.parse(response.body)
        photo = DevicePhoto.find(body["photo_id"])
        device = Device.find_by!(tuya_device_id: "dev-photo-next-1")

        assert_equal Time.utc(2026, 10, 30, 19, 56, 28), photo.next_photo_at
        assert_equal Time.utc(2026, 10, 30, 19, 56, 28), device.next_photo_at
      end

      test "handles photo upload without next_photo_utc cleanly for backwards compatibility" do
        payload = @valid_payload.merge(device_id: "dev-photo-legacy-1")
        assert_not payload.key?(:next_photo_utc)

        post api_v1_photos_url,
          params: payload,
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json

        assert_response :created
        body = JSON.parse(response.body)
        photo = DevicePhoto.find(body["photo_id"])
        device = Device.find_by!(tuya_device_id: "dev-photo-legacy-1")

        assert_nil photo.next_photo_at
        assert_nil device.next_photo_at
      end

      test "returns 422 when image_base64 exceeds maximum allowed size" do
        oversized_base64 = "A" * (Api::V1::PhotosController::MAX_BASE64_BYTES + 10)

        post api_v1_photos_url,
          params: @valid_payload.merge(image_base64: oversized_base64),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json

        assert_response :unprocessable_entity
        body = JSON.parse(response.body)
        assert_match(/exceeds maximum allowed size/, body["error"])
      end

      test "persists gateway power telemetry on photo upload and updates cached device state" do
        post api_v1_photos_url,
          params: @valid_payload.merge(
            device_id: "dev-photo-power-1",
            timestamp_utc: "2026-10-30T14:00:00Z",
            battery_percent: 100,
            is_charging: true,
            charging_status: "full"
          ),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json

        assert_response :created
        photo_ac = DevicePhoto.find(JSON.parse(response.body)["photo_id"])
        assert_equal 100, photo_ac.battery_percent
        assert_equal true, photo_ac.is_charging
        assert_equal "full", photo_ac.charging_status

        # Subsequent photo captured during cottage power outage
        post api_v1_photos_url,
          params: @valid_payload.merge(
            device_id: "dev-photo-power-1",
            timestamp_utc: "2026-10-30T17:00:00Z",
            battery_percent: 22,
            is_charging: false,
            charging_status: "discharging"
          ),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json

        assert_response :created
        photo_outage = DevicePhoto.find(JSON.parse(response.body)["photo_id"])
        assert_equal 22, photo_outage.battery_percent
        assert_equal false, photo_outage.is_charging
        assert_equal "discharging", photo_outage.charging_status
        assert photo_outage.power_outage?
        assert photo_outage.critical_battery?

        device = Device.find_by!(tuya_device_id: "dev-photo-power-1")
        assert_equal 22, device.last_battery_percent
        assert_equal false, device.last_is_charging
        assert_equal "discharging", device.last_charging_status
        assert device.critical_battery?
      end

      test "returns 422 when photo payload has invalid power parameters" do
        post api_v1_photos_url,
          params: @valid_payload.merge(battery_percent: 150),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json
        assert_response :unprocessable_entity

        post api_v1_photos_url,
          params: @valid_payload.merge(charging_status: "invalid_mode"),
          headers: { "Authorization" => "Bearer #{VALID_TOKEN}" },
          as: :json
        assert_response :unprocessable_entity
      end
    end
  end
end
