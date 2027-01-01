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

  it 'serves every file in app/javascript and vendor/javascript from the app' do
    files = Rails.root.glob('{app,vendor}/javascript/**/*.js')
    served = files.map do |file|
      name = file.to_s.split('/javascript/', 2).last
      Rails.application.assets.load_path.find(name).path.to_s
    end

    expect(served).to eq(files.map(&:to_s))
  end

  # Gems can live inside the app folder (vendor/bundle on CI), where Propshaft
  # no longer ranks the app's paths above theirs by location.
  it 'searches the app JavaScript folders before any gem folder' do
    paths = Rails.application.config.assets.paths.map(&:to_s)
    gem_folders = Gem.loaded_specs.values.map { |spec| "#{spec.full_gem_path}/" }
    first_gem = paths.index { |path| path.start_with?(*gem_folders) }

    %w[app/javascript vendor/javascript].each do |folder|
      expect(paths.index(Rails.root.join(folder).to_s)).to be < first_gem
    end
  end

  it 'serves the editor settings from the ckeditor gem' do
    settings = Rails.application.assets.load_path.find('ckeditor/config.js')

    expect(settings.content).to include('config.allowedContent = true')
  end
end
