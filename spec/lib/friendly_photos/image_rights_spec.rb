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

  it 'counts non-commercial licenses as free only for a non-commercial site' do
    flickr = hit(license: 'by-nc-nd')
    commons = hit(license: 'CC BY-NC-SA 2.0')
    expect([described_class.status(flickr), described_class.status(commons)]).to all(eq('not_free'))
    expect(described_class.status(flickr, non_commercial_ok: true)).to eq('free')
    expect(described_class.status(commons, non_commercial_ok: true)).to eq('free')
  end

  it 'never treats a fair-use file as free, even for a non-commercial site' do
    expect(described_class.status(hit(license: 'Non-free media, fair use'), non_commercial_ok: true))
      .to eq('not_free')
  end

  it 'says in plain words what the license asks beyond credit' do
    expect(described_class.conditions(hit(license: 'by-nc-nd')))
      .to eq('non-commercial use only; no changes: show it whole, no cropping')
    expect(described_class.conditions(hit(license: 'CC BY-SA 4.0'))).to eq('share changes under the same license')
    expect(described_class.conditions(hit(license: 'CC BY 4.0'))).to eq('')
  end

  it 'treats the unresolved Wikipedia label as no license' do
    expect(described_class.status(hit(license: FriendlyPhotos::RightsPath::UNRESOLVED_LABEL))).to eq('unknown')
  end
end
