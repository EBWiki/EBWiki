# frozen_string_literal: true

require 'rails_helper'
require 'open3'
require 'tmpdir'

# Every file pinned in config/importmap.rb is loaded as an ES module, where
# top-level `this` is undefined. Old UMD builds that hand `this` to their
# wrapper throw on load, and every import after them in application.js
# never runs.
RSpec.describe 'Vendored JavaScript loaded through the import map' do
  vendor_dir = Rails.root.join('vendor/javascript')
  pinned_vendor_files =
    Rails.root.join('config/importmap.rb').read
         .scan(/^pin\s+'[^']+',\s*to:\s*'([^']+)'/).flatten
         .map { |file| vendor_dir.join(file) }
         .select(&:exist?)

  it 'finds the vendored files pinned in the import map' do
    names = pinned_vendor_files.map { |path| path.basename.to_s }
    expect(names).to include('moment.js', 'underscore.js')
  end

  pinned_vendor_files.each do |path|
    it "#{path.basename} does not pass top-level `this` into its wrapper" do
      source = path.read
      expect(source).not_to match(/^\}\(this,/)
      expect(source).not_to match(/^\}\.call\(this\)\);?\s*$/)
    end
  end

  describe 'loading as a real ES module' do
    let(:node) do
      path, status = Open3.capture2('which', 'node')
      path.strip if status.success?
    end

    # Copied to .mjs so Node loads it as an ES module, as the browser does.
    # A plain .js file would load as CommonJS and hide the bug.
    def global_after_import(file, name)
      Dir.mktmpdir do |dir|
        module_path = File.join(dir, File.basename(file, '.js') + '.mjs')
        FileUtils.cp(Rails.root.join('vendor/javascript', file), module_path)
        script = "await import(#{"file://#{module_path}".to_json}); " \
                 "console.log(typeof globalThis[#{name.to_json}]);"
        out, err, status = Open3.capture3(node, '--input-type=module', '-e', script)
        raise "node failed for #{file}: #{err}" unless status.success?

        out.strip
      end
    end

    before { skip 'node is not installed' unless node }

    it 'defines window.moment' do
      expect(global_after_import('moment.js', 'moment')).to eq('function')
    end

    it 'defines window._' do
      expect(global_after_import('underscore.js', '_')).to eq('function')
    end
  end
end
