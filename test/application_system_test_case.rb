require "test_helper"
require "capybara/selenium/driver_specializations/chrome_driver"

# Work around Capybara 3.40 calling CDP Storage.clearDataForOrigin with origin: "*",
# which newer Chromium releases reject with InvalidArgumentError.
module CapybaraChromeOriginClearPatch
  def execute_cdp(cmd, params = {})
    if cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
      super("Network.clearBrowserCookies")
    else
      super
    end
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeOriginClearPatch)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 390, 640 ] do |driver_option|
    driver_option.add_argument("--disable-gpu")
    driver_option.add_argument("--disable-dev-shm-usage")
  end
end
