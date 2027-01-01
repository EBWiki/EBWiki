# frozen_string_literal: true

require 'digest'
require 'rack/utils'

module EnvBasicAuth
  # Compares presented credentials with the expected ones in constant time.
  # Both sides are hashed first so the comparison never leaks their lengths.
  class CredentialCheck
    def initialize(username:, password:)
      @expected_username = digest(username)
      @expected_password = digest(password)
    end

    def match?(username, password)
      username_ok = Rack::Utils.secure_compare(digest(username), @expected_username)
      password_ok = Rack::Utils.secure_compare(digest(password), @expected_password)
      username_ok & password_ok
    end

    private

    def digest(value)
      Digest::SHA256.hexdigest(value.to_s)
    end
  end
end
