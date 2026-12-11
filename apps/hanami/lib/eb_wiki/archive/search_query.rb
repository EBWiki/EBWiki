# frozen_string_literal: true

module EbWiki
  module Archive
    class SearchQuery
      LIMIT = 200
      NOTICES = {
        empty: "Enter a name, city, or keyword.",
        too_long: "Search text is too long.",
        none: "No cases matched that search."
      }.freeze
      Result = Data.define(:text, :status) do
        def ok?
          status == :ok
        end

        def notice(results_empty:)
          return NOTICES.fetch(status) unless ok?
          return NOTICES.fetch(:none) if results_empty

          nil
        end
      end

      def self.parse(value)
        text = value.to_s.strip.gsub(/\s+/, " ")
        status = status_for(text)
        Result.new(text: (status == :ok) ? text : "", status: status)
      end

      def self.status_for(text)
        return :empty if text.empty?
        return :too_long if text.length > LIMIT

        :ok
      end
    end
  end
end
