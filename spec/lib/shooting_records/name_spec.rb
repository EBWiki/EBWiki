# frozen_string_literal: true

require 'rails_helper'
require 'shooting_records'

RSpec.describe ShootingRecords::Name do
  it 'ignores case, accents, punctuation, hyphens and suffixes' do
    expect(described_class.normalize("José O'Neal-Smith Jr.")).to eq('jose o neal smith')
  end

  it 'returns an empty string for nil' do
    expect(described_class.normalize(nil)).to eq('')
  end
end
