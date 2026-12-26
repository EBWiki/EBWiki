# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Importmap and Bootstrap JavaScript', type: :request do
  describe 'GET /' do
    before { get '/' }

    it 'emits importmap tags for the application entrypoint' do
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('type="importmap"')
      expect(response.body).to include('application')
    end

    it 'pins Bootstrap in the import map instead of a Sprockets manifest' do
      expect(response.body).to match(/"bootstrap"/)
      expect(response.body).not_to include('bootstrap-sprockets')
    end
  end

  describe 'vendored bootstrap.js' do
    let(:bootstrap_source) { Rails.root.join('vendor/javascript/bootstrap.js').read }

    it 'includes Bootstrap 3 plugins as plain JavaScript, not a Sprockets manifest' do
      expect(bootstrap_source).to include('Bootstrap: modal.js v3.4.1')
      expect(bootstrap_source).to include('Bootstrap: tooltip.js v3.4.1')
      expect(bootstrap_source).not_to include('//= require')
    end
  end
end
