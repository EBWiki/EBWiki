# frozen_string_literal: true

require_relative 'plain_text'
require_relative 'rights_path'

module FriendlyPhotos
  # Turns photo search results for a batch of cases into a Markdown list that a
  # person reviews. It only formats: it never attaches or saves a photo.
  #
  #   list = ReviewList.new(search: ->(name:, city:) { [hit, ...] })
  #   list.call([ReviewList::Entry.new(title:, url:, name:, city:)])
  class ReviewList
    Entry = Struct.new(:title, :url, :name, :city, keyword_init: true)
    Section = Struct.new(:text, :found, keyword_init: true)
    private_constant :Section
    DEFAULT_PER_CASE = 3
    NONE_FOUND = 'None found.'
    FORMATS = %i[terminal markdown].freeze

    def initialize(search:, per_case: DEFAULT_PER_CASE, format: :markdown)
      unless FORMATS.include?(format)
        raise ArgumentError, "format must be one of #{FORMATS.join(', ')}"
      end

      @search = search
      @per_case = per_case
      @format = format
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
      found = hits.any? { |hit| !hit.likely_mugshot }
      lines.push(NONE_FOUND, '') unless found
      lines.concat(hit_lines(hits))
      Section.new(text: lines.join("\n").rstrip, found: found)
    end

    def case_line(entry)
      searched = [entry.name, entry.city].map { |part| clean(part) }.reject(&:empty?).join(', ')
      "Case: [Open photo finder](<#{entry.url}>) · Searched for: #{searched}"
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
      title = clean(hit.title.to_s.tr('[]', '()'))
      title = 'Untitled' if title.empty?
      page = RightsPath.sanitize_url(hit.page_url)
      return "#{title} (no source page)" unless page

      "[#{title}](<#{destination(page)}>)"
    end

    # Markdown renderers decode entities such as &amp; inside a link, so only
    # Markdown output escapes ampersands that start an entity. Terminal output
    # preserves the original URL verbatim so copying it stays accurate.
    def destination(url)
      @format == :markdown ? escape_entities(url) : url
    end

    def escape_entities(url)
      url.gsub(/&(?=#?[[:alnum:]]+;)/, '&amp;')
    end

    def rights(hit)
      label = clean(RightsPath.license_label(hit))
      url = RightsPath.sanitize_url(hit.license_url)
      return 'rights: not recorded' if label.empty? && url.nil?

      ['rights:', label, url && "<#{destination(url)}>"].compact.reject(&:empty?).join(' ')
    end

    def clean(value)
      text = PlainText.strip(value.to_s.tr('|', ' ')).gsub(/[[:cntrl:]]/, '')
      text.gsub(/[\\\[\]<>*_~&:@#`]/) { |character| "\\#{character}" }
    end
  end
end
