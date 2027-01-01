# frozen_string_literal: true

module FriendlyPhotosHelper
  SOURCE_LABELS = {
    'wikipedia' => 'Wikipedia',
    'wikimedia_commons' => 'Wikimedia Commons',
    'openverse' => 'Openverse'
  }.freeze

  def friendly_photo_source(hit)
    SOURCE_LABELS.fetch(hit.source.to_s, hit.source.to_s)
  end

  def friendly_photo_image_url(hit)
    url = hit.image_url.to_s
    url if FriendlyPhotos::SourcePolicy.allowed_image_url?(url)
  end

  # The card shows the smaller preview when the source gave a safe one, and
  # falls back to the original. The saved photo is always the original.
  def friendly_photo_preview_url(hit)
    url = hit.preview_url.to_s
    return url if FriendlyPhotos::SourcePolicy.allowed_image_url?(url)

    friendly_photo_image_url(hit)
  end

  def friendly_photo_page_url(hit)
    url = hit.page_url.to_s
    url if FriendlyPhotos::SourcePolicy.allowed_page_url?(url)
  end

  def friendly_photo_rights_tag(hit)
    url = FriendlyPhotos::RightsPath.sanitize_url(hit.license_url)
    return rights_link(url) if url
    return 'No rights link available' if hit.license.to_s.strip != ''

    nil
  end

  def friendly_photo_rejection(hit, record: nil)
    FriendlyPhotos::ApplyCandidate.new.call(hit: hit, record: record).error
  end

  def friendly_photo_case_withheld(record)
    FriendlyPhotos::ApplyCandidate.case_rejection(record)
  end

  # True when the search found results but every one looks like a booking
  # photo, so the page has nothing an editor can use.
  def friendly_photo_all_flagged?(hits)
    hits.any? && hits.all?(&:likely_mugshot)
  end

  def friendly_photo_token(hit, record:)
    FriendlyPhotoCandidateSigner.for(record).token(friendly_photo_fields(hit))
  end

  def friendly_photo_fields(hit)
    {
      source: hit.source, title: hit.title,
      image_url: friendly_photo_image_url(hit),
      page_url: friendly_photo_page_url(hit).to_s,
      license: hit.license, author: hit.author,
      license_url: sanitized_rights_url(hit),
      description: hit.description,
      likely_mugshot: hit.likely_mugshot ? '1' : '0'
    }
  end

  private

  def sanitized_rights_url(hit)
    FriendlyPhotos::RightsPath.sanitize_url(hit.license_url).to_s
  end

  def rights_link(url)
    link_to(
      'Rights path',
      url,
      rel: 'license noopener noreferrer',
      target: '_blank'
    )
  end
end
