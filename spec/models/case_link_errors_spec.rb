# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Case, 'with a resource link that has no address' do
  it 'names the field and says what to do' do
    record = build(:case, links_attributes: { '0' => { title: 'Made-up report', url: '' } })
    record.valid?

    messages = record.errors.map { |error| [described_class.human_attribute_name(error.attribute), error.message] }
    expect(messages).to include(["Link's web address", 'needs to be filled in, or remove the link'])
  end
end
