# frozen_string_literal: true

require 'rails_helper'

# Import-map modules run after the page is parsed, so an inline view script
# that calls jQuery runs before `$` exists and throws. Page scripts belong in
# a module under app/javascript.
RSpec.describe 'Inline scripts in views' do
  Rails.root.glob('app/views/**/*.erb').each do |path|
    it "#{path.relative_path_from(Rails.root)} does not call jQuery from an inline script" do
      inline_scripts = Nokogiri::HTML5.fragment(path.read).css('script:not([src])').map(&:text)
      expect(inline_scripts.grep(/\$\(|jQuery/)).to be_empty
    end
  end

  it 'loads the case page handlers as Stimulus controllers through the import map' do
    expect(Rails.root.join('config/importmap.rb').read).to include("pin_all_from 'app/javascript/controllers'")
    expect(Rails.root.join('app/javascript/application.js').read).to include('import "controllers"')
    %w[blurb_counter file_name show_more popover select2].each do |name|
      expect(Rails.root.join("app/javascript/controllers/#{name}_controller.js")).to exist
    end
  end

  it 'no longer loads the retired page scripts' do
    loaded = %w[app/javascript/application.js config/importmap.rb].map { |path| Rails.root.join(path).read }.join
    expect(loaded).not_to match(/['"](case_pages|cases|popover|underscore)['"]/)
  end
end
