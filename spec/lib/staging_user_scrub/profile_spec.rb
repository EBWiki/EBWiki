# frozen_string_literal: true

require 'rails_helper'
require 'staging_user_scrub'

RSpec.describe StagingUserScrub, 'account names and profile fields' do
  let(:markers) do
    {
      storytime_name: 'marker-storytime', description: 'marker-description',
      state_id: 4242, state: 'marker-state', city: 'marker-city',
      latitude: 12.5, longitude: -45.25,
      facebook_url: 'https://facebook.example/marker-person',
      twitter_url: 'https://twitter.example/marker-person',
      linkedin: 'https://linkedin.example/marker-person'
    }
  end
  let!(:user) do
    create(:user, name: 'Marker Person').tap { |record| record.update_columns(markers) }
  end
  let!(:other_user) { create(:user, name: 'Marker Person') }

  let(:history) do
    Class.new(ApplicationRecord) { self.table_name = 'friendly_id_slugs' }
  end

  def profile_of(record)
    record.reload.attributes.symbolize_keys.slice(:name, :slug, *markers.keys)
  end

  it 'covers every marked profile column' do
    expect(StagingUserScrub::Profile::COLUMNS).to match_array(markers.keys)
  end

  it 'replaces each name and profile link with a unique placeholder' do
    described_class.new.call

    [user, other_user].each do |record|
      expect(profile_of(record)).to include(name: "Member #{record.id}",
                                            slug: "member-#{record.id}")
    end
    expect(User.distinct.count(:slug)).to eq(2)
  end

  it 'clears each profile field' do
    described_class.new.call

    expect(profile_of(user).slice(*markers.keys)).to eq(markers.transform_values { nil })
  end

  it 'stops the old profile link from finding the account' do
    old_slug = user.slug
    expect(old_slug).to eq('marker-person')

    described_class.new.call

    expect { User.friendly.find(old_slug) }.to raise_error(ActiveRecord::RecordNotFound)
    expect(User.friendly.find("member-#{user.id}")).to eq(user)
  end

  it "finishes when a later batch holds an earlier user's final profile link" do
    other_user.update_column(:slug, "member-#{user.id}")

    expect(described_class.new(batch_size: 1).call).to be_clean
    expect(user.reload.slug).to eq("member-#{user.id}")
    expect(other_user.reload.slug).to eq("member-#{other_user.id}")
  end

  it 'gives the same result when run twice' do
    described_class.new.call
    first = [profile_of(user), profile_of(other_user)]

    expect(described_class.new.call).to be_clean
    expect([profile_of(user), profile_of(other_user)]).to eq(first)
  end

  it 'replaces earlier profile links and leaves other records their links' do
    old_links = Array.new(2) do |n|
      history.create!(slug: "marker-person-#{n}", sluggable_id: user.id, sluggable_type: 'User')
    end
    case_link = history.create!(slug: 'marker-case', sluggable_id: user.id, sluggable_type: 'Case')

    expect { described_class.new.call }.not_to change(history, :count)
    old_links.each do |link|
      expect(link.reload.slug).to eq("member-#{user.id}-#{link.id}")
    end
    expect(case_link.reload.slug).to eq('marker-case')
  end

  it 'replaces rollout author names and keeps the change record' do
    entry = RolloutHistory.create!(rollout_name: 'marker-rollout', change_date: Date.current,
                                   change_description: 'Turned on', author_name: 'Marker Person')

    expect { described_class.new.call }.not_to change(RolloutHistory, :count)
    expect(entry.reload.author_name).to eq('Member')
    expect(entry.change_description).to eq('Turned on')
  end

  it 'leaves case data alone' do
    record = create(:case, title: 'Marker case')

    expect { described_class.new.call }.not_to(change { record.reload.attributes })
  end

  %w[production development].each do |environment|
    it "changes no name or profile field when asked to run in #{environment}" do
      before = profile_of(user)

      expect { described_class.new(environment: environment).call }
        .to raise_error(StagingUserScrub::RefusedError, /#{environment}/)
      expect(profile_of(user)).to eq(before)
    end

    it "changes no name or profile field when Rails is running in #{environment}" do
      before = profile_of(user)
      allow(Rails).to receive(:env)
        .and_return(ActiveSupport::EnvironmentInquirer.new(environment))

      expect { described_class.new(environment: 'test').call }
        .to raise_error(StagingUserScrub::RefusedError, /#{environment}/)
      expect(profile_of(user)).to eq(before)
    end
  end

  it 'counts names, profile links and filled profiles before and after' do
    history.create!(slug: 'marker-person-old', sluggable_id: user.id, sluggable_type: 'User')

    before = described_class.new.report
    expect([before.account_names, before.profile_links, before.filled_profiles]).to eq([2, 2, 1])
    expect(before.other_records['earlier profile links']).to eq(1)

    after = described_class.new.call
    expect([after.account_names, after.profile_links, after.filled_profiles]).to eq([0, 0, 0])
    expect(after.other_records['earlier profile links']).to eq(0)
    expect(after).to be_clean
  end

  { name: :account_names, slug: :profile_links }.each do |column, count|
    it "is not clean while only one user's #{column} is left" do
      described_class.new.call
      user.update_column(column, 'marker-left')

      report = described_class.new.report

      expect(report[count]).to eq(1)
      expect(report).not_to be_clean
    end
  end

  StagingUserScrub::Profile::COLUMNS.each do |column|
    it "is not clean while only #{column} is left" do
      described_class.new.call
      user.update_column(column, markers.fetch(column))

      report = described_class.new.report

      expect(report.filled_profiles).to eq(1)
      expect(report).not_to be_clean
    end
  end
end
