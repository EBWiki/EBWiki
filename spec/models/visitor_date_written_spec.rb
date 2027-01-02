# frozen_string_literal: true

require 'rails_helper'

RSpec.describe VisitorDateWritten do
  describe '.parse' do
    it 'reads a valid year-month-day' do
      expect(described_class.parse('2026 April 3')).to eq(Date.new(2026, 4, 3))
    end

    it 'returns nil for an impossible day without raising' do
      expect { described_class.parse('2026 April 31') }.not_to raise_error
      expect(described_class.parse('2026 April 31')).to be_nil
    end
  end
end
