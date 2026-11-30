# frozen_string_literal: true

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

    def route_row(match, row)
      if match.ambiguous?
        enqueue_reviews(match.candidates, row, ambiguous: true)
      elsif match.scorer.auto_accept?
        route_auto_match(match.case_record, match.scorer, row)
      else
        enqueue_reviews(match.candidates, row)
      end
    end

    def route_auto_match(case_record, scorer, row)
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

    # Returns true when a new review row was written. A row for the same case and image,
    # whatever its status, means a person has it already, so a rerun adds nothing.
    def enqueue_review(case_record, row, match_detail)
      image_url = row.victim_image_url
      return false if CaseMpvPhotoReview.exists?(case: case_record, victim_image_url: image_url)

      CaseMpvPhotoReview.create!(
        review_attributes(row).merge(case: case_record, match_detail: match_detail.to_json)
      )
      true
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
