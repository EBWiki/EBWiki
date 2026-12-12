# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RichTextInput do
  let(:this_case) { build(:case, overview: '<p>Shot <strong>twice</strong></p>') }
  let(:builder) { SimpleForm::FormBuilder.new(:case, this_case, ActionView::Base.empty, {}) }
  let(:html) { Nokogiri::HTML.fragment(builder.input(:overview, as: :rich_text)) }

  it 'renders a hidden input that holds the stored HTML' do
    input = html.at_css('input[type=hidden]#case_overview')

    expect(input['name']).to eq 'case[overview]'
    expect(input['value']).to eq '<p>Shot <strong>twice</strong></p>'
    expect(input['data-original-html']).to eq '<p>Shot <strong>twice</strong></p>'
  end

  it 'points a labelled Trix editor at the hidden input' do
    editor = html.at_css('trix-editor')

    expect(editor['input']).to eq 'case_overview'
    expect(editor['aria-label']).to eq 'Overview'
  end
end
