# frozen_string_literal: true

require 'cgi'
require Rails.root.join('lib/friendly_photos/image_size')
require Rails.root.join('lib/friendly_photos/proof/entry')
require Rails.root.join('lib/friendly_photos/proof/sections')
require Rails.root.join('lib/friendly_photos/proof/image_store')
require Rails.root.join('lib/friendly_photos/proof/contact_sheet')

# Builds a one-card contact sheet for a proposed photo of a given size, the
# way bin/friendly_photos_proof does, and reads back how the card shows it.
class ProposedPhotoSheet
  SIZE_LINE = %r{<div class="(?<css>size(?: small)?)">(?<note>[^<]*)</div>}

  def initialize(size_text)
    width, height = size_text.split('x').map { |side| Integer(side, 10) }
    @size = FriendlyPhotos::ImageSize.new(width, height)
  end

  def html
    @html ||= FriendlyPhotos::Proof::ContactSheet.new(section, [image]).to_html
  end

  def square?
    html.include?('width: 250px; height: 250px; object-fit: cover;')
  end

  def size_note
    CGI.unescapeHTML(size_line[:note])
  end

  def marked_red?
    size_line[:css] == 'size small'
  end

  private

  def size_line
    html.match(SIZE_LINE) || raise("no size line on the card:\n#{html}")
  end

  def section
    entry = FriendlyPhotos::Proof::Entry.new(person: 'Jane Doe', case_slug: 'jane-doe',
                                             image_url: 'https://news.example.com/j.jpg',
                                             show_image: true)
    FriendlyPhotos::Proof::Sections::Section.new(key: 'news_sure', title: 'Sure', people: [entry])
  end

  def image
    FriendlyPhotos::Proof::ImageStore::Result.new(file: '000.jpg', image_size: @size)
  end
end
