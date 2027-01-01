# frozen_string_literal: true

# Temporary boot shim: bootstrap-sass checks Sprockets::Rails::VERSION at load time.
# Remove this file once bootstrap-sass is replaced with a Propshaft-friendly stylesheet.
module Sprockets
  module Rails
    VERSION = '3.7.0'

    module Helper
      class AssetNotFound < StandardError
      end
    end
  end
end
