# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'CKEditor routes', type: :routing do
  it 'no longer exposes the CKEditor file browser' do
    expect(get: '/ckeditor/pictures').not_to be_routable
    expect(get: '/ckeditor/attachment_files').not_to be_routable
  end
end
