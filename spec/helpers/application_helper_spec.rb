# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#initials_tile' do
    def tile(name, url)
      Nokogiri::HTML.fragment(helper.initials_tile(name, url, css_class: 'spot')).at('span')
    end

    it 'shows the first two initials and no photo layer without a photo' do
      expect(tile('sample middle person', nil).text).to eq('SM')
      expect(tile('Sample', '').css('.ebwiki-initials-tile__photo')).to be_empty
    end

    it 'lays the photo over the initials as a background' do
      found = tile('Sample Person', '/uploads/photo.jpg')

      expect(found['class']).to eq('ebwiki-initials-tile spot')
      expect(found.at('.ebwiki-initials-tile__photo')['style'])
        .to eq('background-image: url("/uploads/photo.jpg")')
    end

    it 'keeps an address with a quote inside the CSS string' do
      found = tile('Sample Person', '/a") ; color: red; x: url("b')

      expect(found.at('.ebwiki-initials-tile__photo')['style'])
        .to eq('background-image: url("/a%22) ; color: red; x: url(%22b")')
    end
  end

  describe '#avatar_url' do
    let(:user) { instance_double(User, email: '  Someone@Example.COM ') }
    let(:expected_hash) { Digest::SHA256.hexdigest('someone@example.com') }

    it 'hashes the trimmed, lowercased email with SHA-256' do
      expect(helper.avatar_url(user, 200)).to include("/avatar/#{expected_hash}")
    end

    it 'uses https and passes the size' do
      expect(helper.avatar_url(user, 200))
        .to eq("https://gravatar.com/avatar/#{expected_hash}?s=200")
    end

    it 'does not use an MD5 hash' do
      md5 = Digest::MD5.hexdigest('someone@example.com')
      expect(helper.avatar_url(user, 80)).not_to include(md5)
    end
  end
end
