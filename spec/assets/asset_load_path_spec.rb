# frozen_string_literal: true

require 'rails_helper'

# Propshaft serves the first file it finds on its load path. With node_modules on
# that path, the stock npm ckeditor/config.js replaced the ckeditor gem's file,
# and the editor lost its upload links and allowedContent setting.
RSpec.describe 'Asset load path' do
  it 'leaves node_modules out' do
    paths = Rails.application.config.assets.paths.map(&:to_s)

    expect(paths).not_to include(Rails.root.join('node_modules').to_s)
  end

  it 'serves the editor settings from the ckeditor gem' do
    settings = Rails.application.assets.load_path.find('ckeditor/config.js')

    expect(settings.content).to include('config.allowedContent = true')
  end
end
