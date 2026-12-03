# frozen_string_literal: true

require "json"
require_relative "../lib/factory"
Dir[File.join(__dir__, "support/**/*.rb")].each { |file| require file }
