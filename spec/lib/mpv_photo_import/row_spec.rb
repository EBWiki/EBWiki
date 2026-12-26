# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MpvPhotoImport::Row do
  def row(date)
    described_class.new(
      line_number: 2,
      raw: {
        'name' => 'Alice Exact',
        'date' => date,
        'state' => 'OH',
        'victim_image' => 'https://example.com/a.jpg'
      }
    )
  end

  it 'parses a complete iso or us date' do
    expect(row('2020-08-10').date).to eq(Date.new(2020, 8, 10))
    expect(row('8/10/2020').date).to eq(Date.new(2020, 8, 10))
  end

  it 'rejects an incomplete or ambiguous date' do
    expect(row('12').date).to be_nil
    expect(row('1/2/23').date).to be_nil
    expect(row('12').valid_for_matching?).to be(false)
  end
end
