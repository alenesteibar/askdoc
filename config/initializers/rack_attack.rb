# frozen_string_literal: true

Rack::Attack::THROTTLE_PERIOD = 60
Rack::Attack::IP_THROTTLE_LIMIT = 60
Rack::Attack::LOGIN_THROTTLE_LIMIT = 5
Rack::Attack::TOKEN_THROTTLE_LIMIT = 100
Rack::Attack::SIGNUP_THROTTLE_LIMIT = 10
Rack::Attack::SIGNUP_THROTTLE_PERIOD = 3600
Rack::Attack::THROTTLE_ERROR_CODE = "too_many_requests"
Rack::Attack::THROTTLE_ERROR_MESSAGE = "Rate limit exceeded. Retry after #{Rack::Attack::THROTTLE_PERIOD} seconds."

Rack::Attack.safelist("allow localhost") do |request|
  request.ip == "127.0.0.1" || request.ip == "::1"
end

Rack::Attack.throttle("api/ip", limit: Rack::Attack::IP_THROTTLE_LIMIT, period: Rack::Attack::THROTTLE_PERIOD) do |request|
  request.ip if request.path.start_with?("/api/")
end

Rack::Attack.throttle("api/login", limit: Rack::Attack::LOGIN_THROTTLE_LIMIT, period: Rack::Attack::THROTTLE_PERIOD) do |request|
  request.ip if request.post? && request.path == "/api/v1/auth/token"
end

Rack::Attack.throttle("api/token", limit: Rack::Attack::TOKEN_THROTTLE_LIMIT, period: Rack::Attack::THROTTLE_PERIOD) do |request|
  request.env["HTTP_AUTHORIZATION"] if request.path.start_with?("/api/")
end

Rack::Attack.throttle("web/signup", limit: Rack::Attack::SIGNUP_THROTTLE_LIMIT, period: Rack::Attack::SIGNUP_THROTTLE_PERIOD) do |request|
  request.ip if request.post? && request.path == "/users"
end

Rack::Attack.throttled_responder = lambda do |_request|
  body = JSON.generate(
    error: {
      code: Rack::Attack::THROTTLE_ERROR_CODE,
      message: Rack::Attack::THROTTLE_ERROR_MESSAGE
    }
  )
  [ 429, { "Content-Type" => "application/json" }, [ body ] ]
end
