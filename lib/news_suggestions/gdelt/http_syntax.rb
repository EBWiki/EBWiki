# frozen_string_literal: true

module NewsSuggestions
  module Gdelt
    # HTTP/1.1 syntax pieces shared by the reply checks (RFC 9110, 9112).
    module HttpSyntax
      # A header field name or chunk-extension name.
      TOKEN = /[!$%&'*+.^_`|~0-9A-Za-z#-]+/
      # Field value text: tab, space, visible ASCII and bytes 0x80-0xFF;
      # never another control byte (CR and LF included) or DEL.
      FIELD_TEXT = /[^\x00-\x08\x0A-\x1F\x7F]*/
      # Quoted-string pieces: qdtext, and a backslash before any field byte.
      QDTEXT = /[^\x00-\x08\x0A-\x1F\x7F"\\]/
      QUOTED_PAIR = /\\[^\x00-\x08\x0A-\x1F\x7F]/
      QUOTED = /"(?:#{QDTEXT}|#{QUOTED_PAIR})*"/
    end
  end
end
