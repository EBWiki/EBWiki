# frozen_string_literal: true

require 'rails_helper'

# Dart Sass does not know the Sprockets helpers (font-url, image-url and the like). It copies
# them into the compiled CSS unchanged, so the build passes and the file never loads.
RSpec.describe 'stylesheets' do
  it 'use url() and no Sprockets asset helper' do
    offenders = Rails.root.glob('{app,lib,vendor}/assets/stylesheets/**/*.{css,scss}').select do |path|
      path.read.match?(/\b(?:asset|font|image)-(?:url|path)\(/)
    end

    expect(offenders.map { |path| path.relative_path_from(Rails.root).to_s }).to be_empty
  end
end
