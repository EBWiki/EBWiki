# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::RightsPath do
  def hit(overrides = {})
    FriendlyPhotos::Hit.new({
      source: 'wikimedia_commons',
      title: 'Family portrait',
      image_url: 'https://upload.wikimedia.org/wikipedia/commons/a/ab/portrait.jpg',
      page_url: 'https://commons.wikimedia.org/wiki/File:Portrait.jpg',
      license: 'CC BY-SA 4.0',
      license_url: 'https://creativecommons.org/licenses/by-sa/4.0/',
      author: 'Editor',
      description: 'Family photo portrait',
      likely_mugshot: false
    }.merge(overrides))
  end

  describe '.sanitize_url' do
    it 'accepts an allowed HTTPS rights link' do
      url = 'https://creativecommons.org/licenses/by-sa/4.0/'

      expect(described_class.sanitize_url(url)).to eq(url)
    end

    it 'rejects javascript, plain HTTP, and userinfo links' do
      expect(described_class.sanitize_url('javascript:alert(1)')).to be_nil
      expect(described_class.sanitize_url('http://creativecommons.org/licenses/by/4.0/')).to be_nil
      expect(described_class.sanitize_url('https://evil@creativecommons.org/licenses/by/4.0/')).to be_nil
    end
  end

  describe '.recorded?' do
    it 'does not count the Wikipedia page image placeholder as a license' do
      placeholder = hit(source: 'wikipedia', license: 'Wikipedia page image', license_url: nil)

      expect(described_class.recorded?(placeholder)).to be(false)
    end

    it 'still counts a safe rights link that comes with the placeholder' do
      placeholder = hit(source: 'wikipedia', license: 'Wikipedia page image')

      expect(described_class.recorded?(placeholder)).to be(true)
    end
  end

  describe '.history_fragment' do
    it 'keeps the license label and the rights link' do
      fragment = described_class.history_fragment(hit)

      expect(fragment).to eq('CC BY-SA 4.0; https://creativecommons.org/licenses/by-sa/4.0/')
    end

    it 'keeps only the rights link when the label is blank' do
      fragment = described_class.history_fragment(hit(
        license: '',
        license_url: 'https://creativecommons.org/licenses/by-sa/4.0/'
      ))

      expect(fragment).to eq('https://creativecommons.org/licenses/by-sa/4.0/')
    end

    it 'leaves the Wikipedia page image placeholder out of the history' do
      placeholder = hit(source: 'wikipedia', license: 'Wikipedia page image')

      fragment = described_class.history_fragment(placeholder)

      expect(fragment).to eq('https://creativecommons.org/licenses/by-sa/4.0/')
    end

    it 'drops a rights link that is not an allowed HTTPS address' do
      fragment = described_class.history_fragment(hit(license_url: 'javascript:alert(1)'))

      expect(fragment).to eq('CC BY-SA 4.0')
    end
  end

  describe '.attach_comment' do
    it 'puts the label and rights link in the history sentence' do
      comment = described_class.attach_comment(title: "Family\nportrait", hit: hit)

      expect(comment).to eq(
        "Applied reviewed profile picture 'Family portrait' " \
        '(CC BY-SA 4.0; https://creativecommons.org/licenses/by-sa/4.0/).'
      )
    end
  end
end
