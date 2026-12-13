# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # Follows the status line and headers of each reply as SocketLimits reads
    # them, on the raw bytes, before Net::HTTP normalizes anything.
    #
    # It records the status and the first Retry-After of the current reply
    # in `seen`, so a 429 that breaks off before its headers are handed over
    # can still be honoured. Only the line where a reply starts is read as a
    # status line: after a 1xx block another reply follows, but once the
    # final headers end, tracking stops, so chunk sizes and trailers never
    # change `seen`.
    #
    # Every head line is checked first: a field is a token name, a colon and
    # a value with no control bytes but tab; a continuation line (starting
    # with a space or tab) may only follow a field, and folds onto a
    # Retry-After the way Net::HTTP joins it; a line of only whitespace is
    # refused. Anything else raises Net::HTTPBadResponse, so a value with a
    # bare CR never reaches Net::HTTP, which would raise ArgumentError.
    class ReplyTracker
      # The whole line must have the shape Net::HTTPResponse accepts: an
      # optional version, whitespace, exactly three digits, then the end or
      # whitespace and a reason. "HTTP/1.1 4290" records no status.
      STATUS_LINE = %r{\AHTTP(?:/\d+\.\d+)?\s+(\d\d\d)(?:\s+.*)?\z}i
      FIELD_LINE = /\A#{HttpSyntax::TOKEN}[ \t]*:#{HttpSyntax::FIELD_TEXT}\r?\n\z/
      CONTINUATION_LINE = /\A[ \t]#{HttpSyntax::FIELD_TEXT}\r?\n\z/
      BLANK_LINE = /\A\r?\n\z/
      RETRY_AFTER_LINE = /\Aretry-after[ \t]*:(.*)\z/im

      def initialize(seen, clock)
        @seen = seen
        @clock = clock
        @part = :status
      end

      def note(line)
        case @part
        when :status then note_status(line.chomp[STATUS_LINE, 1])
        when :head then note_header(line)
        end
      end

      private

      # A line Net::HTTP would refuse as a status line ends tracking too.
      def note_status(status)
        @seen.status = status&.to_i
        @seen.retry_after = @seen.retry_after_at = nil
        @field_open = @retry_after_open = false
        @part = status ? :head : :body
      end

      def note_header(line)
        if line.match?(BLANK_LINE)
          @part = (100..199).cover?(@seen.status) ? :status : :body
        elsif line.match?(CONTINUATION_LINE) && @field_open
          fold_retry_after(line.strip) if @retry_after_open
        elsif line.match?(FIELD_LINE)
          start_field(line)
        else
          raise Net::HTTPBadResponse, 'malformed header line'
        end
      end

      def start_field(line)
        @field_open = true
        @retry_after_open = false
        value = line[RETRY_AFTER_LINE, 1] unless @seen.retry_after
        note_retry_after(value.strip) if value
      end

      def note_retry_after(value)
        @seen.retry_after = value
        @seen.retry_after_at = @clock.call
        @retry_after_open = true
      end

      def fold_retry_after(more)
        note_retry_after([@seen.retry_after, more].reject(&:empty?).join(' '))
      end
    end
  end
end
