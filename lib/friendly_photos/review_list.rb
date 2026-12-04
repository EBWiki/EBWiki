# frozen_string_literal: true

require_relative 'plain_text'
require_relative 'rights_path'
require_relative 'source_policy'

module FriendlyPhotos
  # Turns photo search results for a batch of cases into a Markdown list that a
  # person reviews. It only formats: it never attaches or saves a photo.
  #
  #   list = ReviewList.new(search: ->(name:, city:) { [hit, ...] })
  #   list.call([ReviewList::Entry.new(title:, path:, name:, city:)])
  class ReviewList
    Entry = Struct.new(:title, :path, :name, :city, keyword_init: true)
    Section = Struct.new(:text, :found, keyword_init: true)
    private_constant :Section
    DEFAULT_PER_CASE = 3
    NONE_FOUND = 'None found.'

    def initialize(search:, per_case: DEFAULT_PER_CASE)
      @search = search
      @per_case = per_case
    end

    def call(entries)
      sections = entries.map { |entry| section(entry, candidates_for(entry)) }
      [heading(sections), *sections.map(&:text)].join("\n\n") << "\n"
    end

    private

    def candidates_for(entry)
      @search.call(name: entry.name, city: entry.city).first(@per_case)
    end

    def heading(sections)
      found = sections.count(&:found)
      [
        '# Photo candidates for cases with no photo',
        '',
        "#{sections.size} cases searched. #{found} with at least one candidate " \
        "that isn't flagged, #{sections.size - found} with none.",
        'Nothing here is attached. A person checks each photo and its rights ' \
        "on the case's photo page before using it."
      ].join("\n")
    end

    def section(entry, hits)
      lines = ["## #{clean(entry.title)}", '', case_line(entry), '']
      lines.concat(hits.empty? ? [NONE_FOUND] : hit_lines(hits))
      Section.new(text: lines.join("\n"), found: hits.any? { |hit| !hit.likely_mugshot })
    end

    def case_line(entry)
      searched = [entry.name, entry.city].map { |part| clean(part) }.reject(&:empty?).join(', ')
      "Case: #{entry.path} · Searched for: #{searched}"
    end

    def hit_lines(hits)
      hits.each_with_index.map { |hit, index| hit_line(hit, index + 1) }
    end

    def hit_line(hit, number)
      parts = [source_link(hit), clean(hit.source), rights(hit)]
      parts << 'FLAGGED: likely booking photo, do not use' if hit.likely_mugshot
      "#{number}. #{parts.reject(&:empty?).join(' · ')}"
    end

    def source_link(hit)
      title = clean(hit.title).tr('[]', '()')
      title = 'Untitled' if title.empty?
      page = hit.page_url.to_s.strip
      return "#{title} (no source page)" unless SourcePolicy.allowed_page_url?(page)

      "[#{title}](#{page})"
    end

    def rights(hit)
      label = clean(hit.license)
      url = RightsPath.sanitize_url(hit.license_url)
      return 'rights: not recorded' if label.empty? && url.nil?

      ['rights:', label, url && "(#{url})"].compact.reject(&:empty?).join(' ')
    end

    def clean(value)
      PlainText.strip(value.to_s.tr('|', ' '))
    end
  end
end
