# frozen_string_literal: true

require "sequel"
require_relative "../../lib/eb_wiki/archive/public_link"
require_relative "../../lib/eb_wiki/archive/read_models"

module EbWiki
  module Repos
    class CaseRepo < EbWiki::DB::Repo
      PAGE_SIZE = 12
      RECENT_LIMIT = 5

      def homepage(page:)
        summaries(page_slice(ordered_cases, page))
      end

      def total_count
        cases.count
      end

      def total_pages
        page_count(total_count)
      end

      def page_number(value)
        number = Integer(value, exception: false)
        (number.nil? || number < 1) ? 1 : number
      end

      def recently_updated
        summaries(cases.order { updated_at.desc }.limit(RECENT_LIMIT).to_a)
      end

      def find(slug)
        record = cases.where(slug: slug.to_s).one
        return unless record

        build_page(record)
      end

      def search(text, page:)
        summaries(page_slice(matching(text), page))
      end

      def search_count(text)
        matching(text).count
      end

      def search_pages(text)
        page_count(search_count(text))
      end

      def map_locations
        cases
          .select(:title, :slug, :city, :latitude, :longitude)
          .exclude(latitude: nil)
          .exclude(longitude: nil)
          .to_a
          .filter_map { |record| location(record) }
      end

      private

      def ordered_cases
        cases.order { [date.desc(nulls: :last), id.desc] }
      end

      def matching(text)
        cases.where(Sequel.lit("tsv @@ plainto_tsquery('english', ?)", text))
      end

      def page_slice(relation, page)
        number = page_number(page)
        relation.limit(PAGE_SIZE).offset((number - 1) * PAGE_SIZE).to_a
      end

      def page_count(count)
        pages = (count.to_f / PAGE_SIZE).ceil
        pages.positive? ? pages : 1
      end

      def summaries(records)
        return [] if records.empty?

        names = subject_names(records.map(&:id))
        labels = state_labels(records.filter_map(&:state_id))
        records.map { |record| summary(record, names, labels) }
      end

      def summary(record, names, labels)
        Archive::CaseSummary.new(
          title: record.title,
          slug: record.slug,
          city: record.city,
          date: record.date,
          state_label: labels[record.state_id],
          subject_names: names.fetch(record.id, [])
        )
      end

      def build_page(record)
        labels = state_labels([record.state_id].compact)
        Archive::CasePage.new(
          title: record.title,
          slug: record.slug,
          city: record.city,
          date: record.date,
          state_label: labels[record.state_id],
          age: record.age,
          blurb: record.blurb,
          overview: record.overview,
          summary: record.summary,
          cause_of_death: record.cause_of_death,
          subjects: subject_lines(record.id),
          agencies: agency_lines(record.id),
          links: link_lines(record.id),
          comments: comment_lines(record.id)
        )
      end

      def subject_names(ids)
        subjects.where(case_id: ids).to_a.group_by(&:case_id).transform_values { |rows|
          rows.map(&:name)
        }
      end

      def subject_lines(case_id)
        subjects.where(case_id: case_id).order { name.asc }.to_a.map { |subject|
          Archive::SubjectLine.new(name: subject.name, age: subject.age)
        }
      end

      def agency_lines(case_id)
        ids = case_agencies.where(case_id: case_id).to_a.map(&:agency_id)
        return [] if ids.empty?

        agencies.where(id: ids).order { name.asc }.to_a.map { |agency|
          Archive::AgencyLine.new(name: agency.name)
        }
      end

      def link_lines(case_id)
        links.where(linkable_type: "Case", linkable_id: case_id).to_a.filter_map { |link|
          Archive::PublicLink.parse(link.url, title: link.title)
        }
      end

      def comment_lines(case_id)
        rows = comments
          .where(commentable_type: "Case", commentable_id: case_id)
          .order { created_at.desc }
          .to_a
        rows = rows.reject { |row| row.content.to_s.strip.empty? }
        names = author_names(rows.filter_map(&:user_id))
        rows.map { |row|
          Archive::CommentLine.new(
            content: row.content.to_s,
            author_name: names.fetch(row.user_id, "A reader"),
            created_at: row.created_at
          )
        }
      end

      def author_names(ids)
        return {} if ids.empty?

        users.where(id: ids).select(:id, :name).to_a.to_h { |user| [user.id, user.name] }
      end

      def state_labels(ids)
        return {} if ids.empty?

        states.where(id: ids).to_a.to_h { |state|
          [state.id, state.ansi_code.to_s.empty? ? state.name : state.ansi_code]
        }
      end

      def location(record)
        latitude = record.latitude
        longitude = record.longitude
        return unless latitude.is_a?(Numeric) && longitude.is_a?(Numeric)
        return unless latitude.finite? && longitude.finite?

        {
          title: record.title,
          slug: record.slug,
          city: record.city,
          latitude: latitude,
          longitude: longitude
        }
      end
    end
  end
end
