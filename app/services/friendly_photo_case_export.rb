# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')

# Prints every case and its people as JSON lines, for the people image
# report. Active Record prevents writes while it runs.
class FriendlyPhotoCaseExport
  def self.call(source:, out: $stdout)
    new(source: source, out: out).call
  end

  def initialize(source:, out:)
    @source = source
    @out = out
  end

  def call
    count = 0
    ActiveRecord::Base.while_preventing_writes do
      Case.includes(:state, :subjects, :links).find_each do |this_case|
        @out.puts FriendlyPhotos::CaseExport.line(record_for(this_case))
        count += 1
      end
    end
    @out.puts FriendlyPhotos::CaseExport.done_line(count)
    count
  end

  private

  def record_for(this_case)
    FriendlyPhotos::CaseRecord.new(
      source: @source, case_id: this_case.id, slug: this_case.slug, title: this_case.title,
      city: this_case.city, state_name: this_case.state&.name, date: this_case.date,
      **people_and_photo_of(this_case)
    )
  end

  def people_and_photo_of(this_case)
    {
      subject_names: this_case.subjects.sort_by(&:id).map(&:name),
      avatar: this_case.read_attribute(:avatar),
      default_avatar_url: this_case.read_attribute(:default_avatar_url),
      source_urls: this_case.links.sort_by(&:id).map(&:url)
    }
  end
end
