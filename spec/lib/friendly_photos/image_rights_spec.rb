# frozen_string_literal: true

require 'rails_helper'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::ImageRights do
  include PeopleReportHelpers

  it 'sorts licenses into free, not free and unknown' do
    expect(described_class.status(hit(license: 'CC BY-SA 4.0'))).to eq('free')
    expect(described_class.status(hit(license: 'Public domain'))).to eq('free')
    expect(described_class.status(hit(license: 'CC0'))).to eq('free')
    expect(described_class.status(hit(license: 'Non-free media, fair use'))).to eq('not_free')
    expect(described_class.status(hit(license: ''))).to eq('unknown')
  end

  it 'treats the unresolved Wikipedia label as no license' do
    expect(described_class.status(hit(license: FriendlyPhotos::RightsPath::UNRESOLVED_LABEL))).to eq('unknown')
  end
end
