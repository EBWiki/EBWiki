# frozen_string_literal: true

module MpvPhotoImport
  # Counts and messages produced by an import run.
  class Report
    attr_reader :auto_matched, :review_queue, :rejected, :skipped, :kept, :errors

    def initialize
      @auto_matched = 0
      @review_queue = 0
      @rejected = 0
      @skipped = 0
      @kept = 0
      @errors = []
    end

    def record_auto_match!
      @auto_matched += 1
    end

    def record_review!
      @review_queue += 1
    end

    def record_rejected!
      @rejected += 1
    end

    def record_skipped!
      @skipped += 1
    end

    # A matched case whose photo was left alone: already linked, hidden or removed by a
    # person, or already waiting in the review queue.
    def record_kept!
      @kept += 1
    end

    def record_error(message)
      @errors << message
    end

    def to_h
      {
        auto_matched: auto_matched,
        review_queue: review_queue,
        rejected: rejected,
        skipped: skipped,
        kept: kept,
        error_count: errors.size
      }
    end

    def errors?
      errors.any?
    end

    def summary
      to_h.merge(errors: errors)
    end
  end
end
