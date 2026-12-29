module Api
  module V1
    class BaseController < ActionController::API
      class InvalidPowerParameterError < StandardError; end

      include ActionController::HttpAuthentication::Token::ControllerMethods
      include ActionController::RateLimiting

      rate_limit to: 60, within: 1.minute

      before_action :authenticate_ingest_token!

      private

      def extract_power_attributes!
        raw_pct = params[:battery_percent]
        battery_percent = if raw_pct.nil? || raw_pct == ""
          nil
        elsif raw_pct.is_a?(Integer)
          raw_pct
        elsif raw_pct.is_a?(String) && raw_pct.strip.match?(/\A-?\d+\z/)
          raw_pct.strip.to_i
        else
          raise InvalidPowerParameterError, "battery_percent must be an integer between 0 and 100"
        end

        raw_charging = params[:is_charging]
        is_charging = if raw_charging.nil? || raw_charging == ""
          nil
        elsif [ true, false, "true", "false", 1, 0, "1", "0" ].include?(raw_charging)
          ActiveModel::Type::Boolean.new.cast(raw_charging)
        else
          raise InvalidPowerParameterError, "is_charging must be a boolean"
        end

        charging_status = params[:charging_status].to_s.strip.downcase.presence

        {
          battery_percent: battery_percent,
          is_charging: is_charging,
          charging_status: charging_status
        }
      end

      def authenticate_ingest_token!
        expected_token = ENV["INGEST_BEARER_TOKEN"].to_s

        if expected_token.blank?
          render json: { error: "Server INGEST_BEARER_TOKEN is not configured" }, status: :internal_server_error
          return
        end

        authenticated = authenticate_with_http_token do |token, _options|
          ActiveSupport::SecurityUtils.secure_compare(token.to_s, expected_token)
        end

        return if authenticated

        render json: { error: "Unauthorized" }, status: :unauthorized
      end
    end
  end
end
