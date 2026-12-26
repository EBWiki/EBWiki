# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::ApplyCandidate do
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

  def outcome(overrides = {})
    described_class.new.call(hit: hit(overrides))
  end

  it 'refuses a photo with no license label or rights link' do
    result = outcome(license: '', license_url: '')

    expect(result.success).to be(false)
    expect(result.error).to include('no recorded license or rights path')
  end

  it 'refuses a Wikipedia page image whose rights were never resolved' do
    result = outcome(source: 'wikipedia', license: 'Wikipedia page image', license_url: nil)

    expect(result.success).to be(false)
    expect(result.error).to include('no recorded license or rights path')
  end

  it 'allows a portrait when only the rights link is present' do
    result = outcome(license: '', license_url: 'https://creativecommons.org/licenses/by-sa/4.0/')

    expect(result.success).to be(true)
    expect(result.error).to be_nil
  end

  it 'refuses a portrait when the rights link is not an allowed HTTPS address' do
    result = outcome(license: 'CC BY-SA 4.0', license_url: 'javascript:alert(1)')

    expect(result.success).to be(false)
    expect(result.error).to include('invalid rights path URL')
  end

  it 'refuses a booking photo' do
    result = outcome(description: 'County jail booking photo')

    expect(result.success).to be(false)
    expect(result.error).to include('not a healthy profile picture')
  end

  it 'refuses a photo described as a mug shot, with a space' do
    result = outcome(description: 'Mug shot of Al Capone')

    expect(result.success).to be(false)
    expect(result.error).to include('not a healthy profile picture')
  end
end
