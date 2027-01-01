# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../lib/friendly_photos/size_hints'

RSpec.describe FriendlyPhotos::SizeHints do
  def size(width, height)
    FriendlyPhotos::ImageSize.new(width, height)
  end

  it 'reads the size image servers spell out in the address' do
    {
      'https://bloximages.example.com/content/tncms/custom/image/74.jpg?resize=600%2C180' => size(600, 180),
      'https://www.post-gazette.com/resizer/v2/S3.jpg?auth=01&width=1280&height=720&smart=true' => size(1280, 720),
      'https://www.mercurynews.com/wp-content/uploads/2017/03/fatal.jpg?w=3600&h=2400' => size(3600, 2400),
      'https://blogger.googleusercontent.com/img/b/R29v/w1200-h630-p-k-no-nu/Briscoe.jpg' => size(1200, 630),
      'https://assets1.cbsnewsstatic.com/hub/i/r/2015/04/29/thumbnail/1200x630/6e2e/restrict.jpg' => size(1200, 630),
      'https://scnow.example.com/a.jpg?crop=500%2C500%2C0%2C20&resize=200%2C200&order=crop%2Cresize' => size(200, 200)
    }.each do |address, expected|
      expect(described_class.from_address(address)).to eq(expected), address
    end
  end

  it 'gives nil when the address names no size, or only one side' do
    ['https://gunmemorial.org/og_image?victimId=104585', 'https://news.example.com/a.jpg?width=700',
     'https://news.example.com/c=0-151-1632-1073/a.jpg', 'https://news.example.com/a.jpg?resize=0%2C0',
     'not a url at all', nil].each do |address|
      expect(described_class.from_address(address)).to be_nil, address.inspect
    end
  end
end
