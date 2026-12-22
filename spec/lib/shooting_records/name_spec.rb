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

  it 'keeps letters from other scripts, so different names stay different' do
    expect(described_class.normalize('王小明')).to eq('王小明')
    expect(described_class.normalize('李华')).not_to eq(described_class.normalize('王小明'))
  end

  it 'keeps non-Latin combining vowel signs so distinct names do not collapse' do
    expect(described_class.normalize('कुल')).to eq('कुल')
    expect(described_class.normalize('कूल')).to eq('कूल')
    expect(described_class.normalize('कुल')).not_to eq(described_class.normalize('कूल'))
  end

  it 'returns an empty string when there are no letters or digits' do
    expect(described_class.normalize('???')).to eq('')
    expect(described_class.normalize("\u0301")).to eq('')
  end
end
