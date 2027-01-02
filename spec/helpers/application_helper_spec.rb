# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#initials_tile' do
    def tile(name, url)
      Nokogiri::HTML.fragment(helper.initials_tile(name, url, css_class: 'spot')).at('span')
    end

    it 'shows the first two initials and no photo layer without a photo' do
      found = tile('sample middle person', nil)
      expect(found.text).to eq('SM')
      expect(found.css('.ebwiki-initials-tile__photo')).to be_empty
      expect(found['aria-label']).to eq('sample middle person, no photograph on file')
    end

    it 'lays the photo over the initials as a decorative image' do
      found = tile('Sample Person', '/uploads/photo.jpg')
      photo = found.at('img.ebwiki-initials-tile__photo')

      expect(found['class']).to eq('ebwiki-initials-tile spot')
      expect(photo['src']).to eq('/uploads/photo.jpg')
      expect(photo['alt']).to eq('')
    end

    it 'keeps an address with a quote inside the src attribute' do
      photo = tile('Sample Person', '/a" onerror="alert(1)').at('img')

      expect(photo['src']).to eq('/a" onerror="alert(1)')
      expect(photo['onerror']).to be_nil
    end
  end

  describe '#avatar_url' do
    let(:user) { instance_double(User, email: '  Someone@Example.COM ') }
    let(:expected_hash) { Digest::SHA256.hexdigest('someone@example.com') }

    it 'hashes the trimmed, lowercased email with SHA-256' do
      expect(helper.avatar_url(user, 200)).to include("/avatar/#{expected_hash}")
    end

    it 'uses https, passes the size and asks for a blank stand-in' do
      expect(helper.avatar_url(user, 200))
        .to eq("https://gravatar.com/avatar/#{expected_hash}?s=200&d=blank")
    end

    it 'does not use an MD5 hash' do
      md5 = Digest::MD5.hexdigest('someone@example.com')
      expect(helper.avatar_url(user, 80)).not_to include(md5)
    end
  end
end
