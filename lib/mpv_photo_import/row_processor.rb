# frozen_string_literal: true

require 'uri'

require_relative 'case_matcher'
require_relative 'mugshot_url_rejector'

module MpvPhotoImport
  # Routes one MPV row: link the photo, queue it for review, reject it, or leave the case alone.
  #
  # An import never overwrites a photo a person already decided on: a hidden or removed
  # photo stays as it is, and a different photo for a case that already has one goes to review.
  class RowProcessor
    PHOTO_STATUS_SHOWN = 'shown'

    def initialize(report:, logger: Rails.logger)
      @report = report
      @logger = logger
    end

    def call(row)
      return report.record_skipped! unless row.valid_for_matching?
      return report.record_skipped! unless http_image_url?(row.victim_image_url)
      return report.record_rejected! if mugshot_url?(row)

      match = CaseMatcher.new(row).best_match
      return report.record_skipped! if match.nil?

      route_row(match, row)
    end

    private

    attr_reader :report, :logger

    def mugshot_url?(row)
      MugshotUrlRejector.rejected?(row.victim_image_url, source_page_url: row.photo_source_url)
    end

    def http_image_url?(value)
      uri = URI.parse(value.to_s)
      uri.is_a?(URI::HTTP) && uri.host.present?
    rescue URI::InvalidURIError
      false
    end

    def route_row(match, row)
      if match.ambiguous?
        enqueue_reviews(match.candidates, row, ambiguous: true)
      elsif match.scorer.auto_accept?
        route_auto_match(match.case_record, row)
      else
        enqueue_reviews(match.candidates, row)
      end
    end

    def route_auto_match(case_record, row)
      case_record.with_lock do
        case_record.reload
        record_locked_auto_match(case_record, row)
      end
    end

    def record_locked_auto_match(case_record, row)
      current = CaseMatcher.new(row).scorer_for(case_record)
      return enqueue_reviews([[case_record, current]], row) unless current.auto_accept?

      write_current_photo(case_record, current, row)
    end

    def write_current_photo(case_record, scorer, row)
      if photo_decided?(case_record, row)
        report.record_kept!
      elsif case_record.photo_url.present?
        enqueue_reviews([[case_record, scorer]], row, replaces_photo: true)
      else
        apply_auto_match(case_record, row)
        report.record_auto_match!
      end
    end

    def photo_decided?(case_record, row)
      return true if case_record.photo_hidden? || case_record.photo_removed?

      case_record.photo_url == row.victim_image_url
    end

    def apply_auto_match(case_record, row)
      case_record.update!(
        photo_url: row.victim_image_url,
        photo_source_url: row.photo_source_url,
        photo_credit: row.photo_credit,
        photo_status: PHOTO_STATUS_SHOWN
      )
    end

    def enqueue_reviews(candidates, row, **flags)
      created = candidates.count do |case_record, scorer|
        enqueue_review(case_record, row, scorer.match_detail.merge(flags))
      end
      created.positive? ? report.record_review! : report.record_kept!
    end

    # Returns the new review row, or nil when one exists for the same case and image.
    # Whatever its status, a person has it already, so a rerun adds nothing.
    def enqueue_review(case_record, row, match_detail)
      image_url = row.victim_image_url
      return if CaseMpvPhotoReview.exists?(case: case_record, victim_image_url: image_url)

      CaseMpvPhotoReview.create!(
        review_attributes(row).merge(case: case_record, match_detail: match_detail.to_json)
      )
    rescue ActiveRecord::RecordNotUnique
      nil
    rescue ActiveRecord::RecordInvalid => e
      raise unless taken_image?(e)

      nil
    end

    def taken_image?(error)
      error.record.errors.details[:victim_image_url]&.any? { |detail| detail[:error] == :taken }
    end

    def review_attributes(row)
      {
        mpv_name: row.name,
        mpv_date: row.date,
        mpv_state: row.state_code,
        victim_image_url: row.victim_image_url,
        photo_source_url: row.photo_source_url,
        photo_credit: row.photo_credit
      }
    end
  end
end
