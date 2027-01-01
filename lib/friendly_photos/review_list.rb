# frozen_string_literal: true

require_relative 'case_match'
require_relative 'person_name'
require_relative 'plain_text'
require_relative 'rights_path'

module FriendlyPhotos
  # Turns photo search results for a batch of cases into a Markdown list that a
  # person reviews. It only formats: it never attaches or saves a photo.
  #
  #   list = ReviewList.new(search: ->(name:, city:, state:, year:) { [hit, ...] })
  #   list.call([ReviewList::Entry.new(title:, url:, name:, city:, state:, year:)])
  #
  # The search calls its block with each provider that failed. A case with a
  # failed search and no usable photo is listed as failed, not as none found.
  class ReviewList
    Entry = Struct.new(:title, :url, :name, :city, :state, :year, keyword_init: true)
    Section = Struct.new(:title, :text, :status, :failed, keyword_init: true)
    private_constant :Section
    DEFAULT_PER_CASE = 3
    NONE_FOUND = 'None found.'
    NOT_SEARCHED = 'Not searched: the name needs a first and a last name.'
    FAILED_CASES = 'A search failed for these cases, so their results may be incomplete. ' \
                   'Run the list again:'
    SEARCH_FAILED = 'No usable photo yet, but a search failed. This is not a "none found" result.'

    def initialize(search:, per_case: DEFAULT_PER_CASE)
      @search = search
      @per_case = per_case
    end

    def call(entries)
      sections = entries.map { |entry| section(entry) }
      [heading(sections), *sections.map(&:text)].join("\n\n") << "\n"
    end

    private

    def heading(sections)
      [
        '# Photo candidates for cases with no photo',
        '',
        summary(sections),
        *failed_cases(sections),
        'Nothing here is attached. A person checks each photo and its rights ' \
        "on the case's photo page before using it."
      ].join("\n")
    end

    def summary(sections)
      count = sections.map(&:status).tally
      parts = [
        "#{count.fetch(:found, 0)} with at least one candidate that isn't flagged",
        "#{count.fetch(:none, 0)} with none"
      ]
      parts << "#{count[:failed]} unknown because a search failed" if count[:failed]
      parts << "#{count[:not_searched]} not searched" if count[:not_searched]
      "#{sections.size} cases checked. #{parts.join(', ')}."
    end

    def failed_cases(sections)
      failed = sections.reject { |section| section.failed.empty? }
      return [] if failed.empty?

      lines = failed.map { |section| "- #{section.title}: #{section.failed.join(', ')}" }
      ['', FAILED_CASES, '', *lines, '']
    end

    def section(entry)
      failed = []
      searchable = !PersonName.new(entry.name).last.nil?
      hits = candidates_for(entry) { |provider| failed << clean(provider) }
      status = status_for(hits, failed, searchable)
      # The backslash keeps a title such as "1. Name" from starting a list in the failed cases.
      title = clean(entry.title).sub(/\A\d*\K(?=[.)+-])/, '\\')
      text = body(title, entry, hits, status, failed)
      Section.new(title: title, text: text, status: status, failed: failed)
    end

    def candidates_for(entry, &)
      @search.call(**entry.to_h.slice(:name, :city, :state, :year), &).first(@per_case)
    end

    def status_for(hits, failed, searchable)
      return :found if hits.any? { |hit| !hit.likely_mugshot }
      return :not_searched unless searchable

      failed.empty? ? :none : :failed
    end

    def body(title, entry, hits, status, failed)
      lines = ["## #{title}", '', case_line(entry, status), '']
      lines.push("Search failed: #{failed.join(', ')}.", '') unless failed.empty?
      note = { none: NONE_FOUND, failed: SEARCH_FAILED, not_searched: NOT_SEARCHED }[status]
      lines.push(note, '') if note
      lines.concat(hit_lines(hits))
      lines.join("\n").rstrip
    end

    def case_line(entry, status)
      searched = status != :not_searched
      label = searched ? 'Searched for' : 'Name'
      words = [entry.name, (entry.city if searched)].map { |part| clean(part) }.reject(&:empty?)
      "Case: [Open photo finder](<#{entry.url}>) · #{label}: #{words.join(', ')}"
    end

    def hit_lines(hits)
      hits.each_with_index.map { |hit, index| hit_line(hit, index + 1) }
    end

    def hit_line(hit, number)
      parts = [source_link(hit), clean(hit.source), rights(hit), CaseMatch.label(hit)]
      parts << 'FLAGGED: likely booking photo, do not use' if hit.likely_mugshot
      "#{number}. #{parts.reject(&:empty?).join(' · ')}"
    end

    def source_link(hit)
      title = clean(hit.title.to_s.tr('[]', '()'))
      title = 'Untitled' if title.empty?
      page = RightsPath.sanitize_url(hit.page_url)
      return "#{title} (no source page)" unless page

      "[#{title}](<#{page.gsub('&', '&amp;')}>)"
    end

    def rights(hit)
      label = clean(RightsPath.license_label(hit))
      url = RightsPath.sanitize_url(hit.license_url)
      return 'rights: not recorded' if label.empty? && url.nil?

      ['rights:', label, url && "<#{url}>"].compact.reject(&:empty?).join(' ')
    end

    def clean(value)
      text = PlainText.strip(value.to_s.tr('|', ' ')).gsub(/[[:cntrl:]]/, '')
      text.gsub(/[\\\[\]<>*_~&:@#`]/) { |character| "\\#{character}" }
    end
  end
end
