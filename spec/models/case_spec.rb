# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Case do
  describe 'validity' do
    it { should validate_presence_of(:city).with_message('Please add a city.') }

    it do
      should validate_presence_of(:overview)
        .with_message('An overview of the case is required')
    end

    it do
      should validate_presence_of(:summary).with_message('Please use the last field at the ' \
             'bottom of this form to summarize your edits to the case.')
    end

    it do
      should validate_presence_of(:state_id)
        .with_message('Please specify the state where this incident occurred before saving.')
    end

    it 'should not accept dates in the future' do
      this_case = build(:case, date: 10.days.from_now)
      expect(this_case).to be_invalid
      expect(this_case.errors.to_a).to include('Date must be in the past')
    end
  end

  describe 'case map cache' do
    let(:cache) { ActiveSupport::Cache::MemoryStore.new }

    before { allow(Rails).to receive(:cache).and_return(cache) }

    let!(:this_case) { create(:case, title: 'Mapped case') }
    let!(:generation_before) { Maps::CasePinSource.generation(cache:) }

    def current_generation
      Maps::CasePinSource.generation(cache:)
    end

    it 'retires the cached pins when the case is removed' do
      this_case.destroy

      expect(current_generation).not_to eq(generation_before)
    end

    it 'retires the cached pins when a field shown on the pin changes' do
      this_case.update!(title: 'Renamed case', summary: 'Renamed')

      expect(current_generation).not_to eq(generation_before)
    end

    it 'keeps the cached pins when only other fields change' do
      this_case.update!(overview: 'A longer overview of the case.', summary: 'Overview')

      expect(current_generation).to eq(generation_before)
    end

    it 'retires the cached pins when a pin field and then another field change in one transaction' do
      Case.transaction do
        this_case.update!(title: 'Renamed case', summary: 'Renamed')
        this_case.update!(overview: 'A longer overview of the case.', summary: 'Overview')
      end

      expect(current_generation).not_to eq(generation_before)
    end

    it 'keeps a committed pin change when a later nested savepoint on the same case rolls back' do
      Case.transaction do
        this_case.update!(title: 'Renamed case', summary: 'Renamed')
        Case.transaction(requires_new: true) do
          this_case.update!(overview: 'A longer overview of the case.', summary: 'Overview')
          raise ActiveRecord::Rollback
        end
      end

      expect(this_case.reload.title).to eq('Renamed case')
      expect(current_generation).not_to eq(generation_before)
    end

    it 'keeps a committed change and reports the error when the cache cannot be written' do
      failure = Errno::ENOSPC.new('cache disk full')
      allow(Maps::CasePinSource).to receive(:expire).and_raise(failure)
      allow(Rails.error).to receive(:report)

      expect { this_case.update!(title: 'Renamed case', summary: 'Renamed') }.not_to raise_error
      expect { create(:case).destroy }.not_to raise_error
      expect(this_case.reload.title).to eq('Renamed case')
      # Once for the rename, and once each for the new case's creation and its removal.
      expect(Rails.error).to have_received(:report)
        .with(failure, hash_including(handled: true, severity: :warning)).exactly(3).times
    end

    it 'forgets a pin change that was rolled back' do
      Case.transaction do
        this_case.update!(title: 'Renamed case', summary: 'Renamed')
        raise ActiveRecord::Rollback
      end
      this_case.reload.update!(overview: 'A longer overview of the case.', summary: 'Overview')

      expect(current_generation).to eq(generation_before)
    end
  end

  describe 'blurb' do
    it { should validate_presence_of(:blurb).with_message('A blurb about the case is required.') }
    it { should validate_length_of(:blurb).is_at_most(Case::MAX_BLURB_CHARACTERS) }
  end
end

describe 'versioning', versioning: true do

  it 'adds a version when the title is changed' do
    this_case = FactoryBot.create(:case)
    old_title = this_case.title
    this_case.update!(title: 'A New Title')
    expect(this_case).to have_a_version_with title: old_title
  end

  it 'adds a version when the overview is changed' do
    this_case = FactoryBot.create(:case)
    old_overview = this_case.overview
    this_case.update!(overview: 'An Old Case')
    expect(this_case).to have_a_version_with overview: old_overview
  end

  it 'adds a version when the date is changed' do
    this_case = FactoryBot.create(:case)
    old_date = this_case.date
    this_case.update!(date: Date.current.yesterday)
    expect(this_case).to have_a_version_with date: old_date
  end

  it 'adds a version when the city is changed' do
    this_case = FactoryBot.create(:case)
    old_city = this_case.city
    this_case.update!(city: 'Buffalo')
    expect(this_case).to have_a_version_with city: old_city
  end

  it 'adds a version when the video url is changed' do
    this_case = FactoryBot.create(:case)
    old_video_url = this_case.video_url
    this_case.update!(video_url: 'new_video.com')
    expect(this_case).to have_a_version_with video_url: old_video_url
  end

  it 'adds a version when the slug is changed' do
    this_case = FactoryBot.create(:case)
    old_slug = this_case.slug
    this_case.update!(slug: 'joel-osteen')
    expect(this_case).to have_a_version_with slug: old_slug
  end

  it 'copies the this_case.summary attribute to version.comment' do
    this_case = FactoryBot.create(:case, title: 'The Title')
    this_case.update!(title: 'The Title has changed', summary: 'fixed the title')
    expect(this_case.versions.last.comment).to eq 'fixed the title'
  end
end

describe 'slugs' do
  it 'adds city to slug to maintain uniqueness' do
    this_case = FactoryBot.create(:case, title: 'The Title')
    this_case2 = FactoryBot.create(:case, title: 'The Title')
    expect(this_case2.slug).to eq 'the-title-albany'
    expect(this_case.slug).not_to eq this_case2.slug
  end

  it 'updates slug if this_case title is updated' do
    this_case = FactoryBot.create(:case, title: 'The Title')
    this_case.slug = nil
    this_case.title = 'Another Title'
    this_case.save!
    this_case.reload
    expect(this_case.slug).to eq 'another-title'
  end
end

describe '#new', versioning: true do
  it 'takes three parameters and returns an Case object' do
    this_case = build(:case)
    expect(this_case).to be_an_instance_of Case
  end
end

describe '#title', versioning: true do
  it 'returns the correct title' do
    this_case = build(:case)
    expect(this_case.title).to include 'Title'
  end
end

describe 'follower_count', versioning: true do
  let(:test_case) { create(:case) }
  let(:user) { create(:user) }

  before(:each) { user.follow(test_case) }

  it 'gives the correct followers count' do
    expect(test_case.followers.count).to eq(1)
  end
end

describe '#content', versioning: true do
  it 'returns the correct content' do
    this_case = build(:case)
    expect(this_case.overview).to eq 'A new case'
  end
end

describe 'geocoded', versioning: true do
  it 'generates longitude and latitude from city and state on save' do
    this_case = FactoryBot.create(:case)
    expect(this_case.latitude).to be_a(Float)
    expect(this_case.longitude).to be_a(Float)
  end

  it 'updates geocoded coordinates when relevant fields are updated' do
    this_case = FactoryBot.create(:case)
    ohio = FactoryBot.create(:state_ohio)

    expect do
      this_case.update(city: 'Worthington',
                                  state_id: ohio.id,
                                  address: '1867 Irving Road',
                                  zipcode: '43085')
    end.to(change { this_case.latitude })
  end
end

describe '#nearby_cases', versioning: true do
  it 'returns an empty array if no cases are nearby' do
    this_case = FactoryBot.create(:case)
    expect(this_case.nearby_cases).to be_empty
  end

  it 'does not raise an error if the nearbys method returns nil' do
    this_case = FactoryBot.create(:case)
    allow(this_case).to receive(:nearbys).and_return(nil)
    expect { this_case.nearby_cases }.not_to raise_error
  end
end

describe '#default_avatar_url', versioning: true do
  it 'takes the avatars default URL and turns this into a column' do
    this_case = FactoryBot.create(:case)
    avatar_mock = double('Avatar', url: 'https://avatar.com')
    allow(this_case).to receive(:default_avatar_url).and_return(avatar_mock.url)
    expect(this_case.default_avatar_url).to_not be_nil
  end

  it 'keeps a reviewed portrait address when the case is saved again' do
    portrait = 'https://upload.wikimedia.org/wikipedia/commons/a/ab/portrait.jpg'
    this_case = FactoryBot.create(:case, default_avatar_url: portrait)

    this_case.update!(summary: 'Noted a follow-up edit')

    expect(this_case.reload.default_avatar_url).to eq(portrait)
  end
end

describe '.search_text' do
  let(:texas) { FactoryBot.create(:state_texas) }
  let(:louisiana) { FactoryBot.create(:state_louisiana) }
  let!(:houston_case) do
    FactoryBot.create(
      :case,
      title: 'Police shooting in Houston',
      blurb: 'Officer-involved shooting downtown',
      overview: 'A detailed overview of the Houston incident',
      city: 'Houston',
      state: texas,
      summary: 'initial entry'
    )
  end
  let!(:baton_rouge_case) do
    FactoryBot.create(
      :case,
      title: 'Vehicular incident in Baton Rouge',
      blurb: 'Traffic stop escalation',
      overview: 'Different unrelated content',
      city: 'Baton Rouge',
      state: louisiana,
      summary: 'initial entry'
    )
  end

  it 'matches text in the title' do
    results = Case.search_text('shooting')
    expect(results).to include(houston_case)
    expect(results).not_to include(baton_rouge_case)
  end

  it 'matches text in the blurb' do
    results = Case.search_text('escalation')
    expect(results).to include(baton_rouge_case)
    expect(results).not_to include(houston_case)
  end

  it 'matches text in the city' do
    results = Case.search_text('Houston')
    expect(results).to include(houston_case)
    expect(results).not_to include(baton_rouge_case)
  end

  it 'supports prefix matching' do
    results = Case.search_text('shoot')
    expect(results).to include(houston_case)
  end

  it 'returns an empty relation when no rows match' do
    expect(Case.search_text('nonexistent_term_xyz')).to be_empty
  end

  it 'returns an ActiveRecord::Relation that supports chaining' do
    chained = Case.search_text('shooting').where(city: 'Houston')
    expect(chained).to include(houston_case)
    expect(chained).not_to include(baton_rouge_case)
  end
end

describe 'scopes', versioning: true do
  let(:dc) { FactoryBot.create(:state_dc) }
  let(:louisiana) { FactoryBot.create(:state_louisiana) }
  let(:texas) { FactoryBot.create(:state_texas) }

  let!(:texas_case) { create(:case, city: 'Houston', state: texas) }
  let!(:louisiana_case) { create(:case, city: 'Baton Rouge', state: louisiana, date: 2.weeks.ago) }
  let!(:dc_case) { create(:case, city: 'Washington', state: dc, date: 1.year.ago) }

  before(:each) do
    louisiana_case.update!(created_at: 2.weeks.ago, updated_at: 2.weeks.ago)
    dc_case.update!(created_at: 1.year.ago, updated_at: 1.year.ago)
  end

  it 'returns the most recently occurring cases' do
    recent_cases = Case.most_recent_occurrences 1.month.ago
    expect(recent_cases.count).to eq 2
    expect(recent_cases.to_a).not_to include(dc_case)
  end

  it 'returns cases sorted by update date' do
    sorted_cases = Case.sorted_by_update 2
    expect(sorted_cases.to_a).not_to include(dc_case)
  end

  context 'based on follows' do
    let(:users) { create_pair(:user) }

    before(:each) do
      users.each do |u|
        u.follow(texas_case)
        u.follow(dc_case)
      end
      users[0].follow(louisiana_case)
    end

    it 'returns cases sorted by number of followers' do
      sorted_cases = Case.sorted_by_followers 2
      expect(sorted_cases.count).to eq 2
      expect(sorted_cases.to_a).not_to include(louisiana_case)
    end
  end
end

describe '#portrait_attribution' do
  it 'clears the portrait credit when an upload replaces the portrait' do
    this_case = FactoryBot.create(
      :case, portrait_creator: 'Jane Photographer', portrait_license: 'CC BY 4.0',
             portrait_source_url: 'https://en.wikipedia.org/wiki/Jane_Doe',
             portrait_license_url: 'https://creativecommons.org/licenses/by/4.0/'
    )
    allow(this_case).to receive(:will_save_change_to_avatar?).and_return(true)

    this_case.update!(summary: 'Uploaded a photo')

    expect(this_case.reload.portrait_attribution).to be_empty
  end

  it 'clears the portrait credit when a real file upload replaces the portrait' do
    this_case = FactoryBot.create(
      :case, portrait_creator: 'Jane Photographer', portrait_license: 'CC BY 4.0',
             portrait_source_url: 'https://en.wikipedia.org/wiki/Jane_Doe',
             default_avatar_url: 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg'
    )
    expect(this_case.reload.portrait_attribution).not_to be_empty

    this_case.update!(avatar: Rack::Test::UploadedFile.new(
      Rails.root.join('spec/fixtures/files/portrait.png'), 'image/png'
    ))
    this_case.reload

    expect(this_case.portrait_attribution).to be_empty
    expect(this_case.default_avatar_url).to end_with('portrait.png')
  end
end
