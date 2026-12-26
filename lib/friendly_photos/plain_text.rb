# frozen_string_literal: true

require 'cgi'

module FriendlyPhotos
  module PlainText
    # An HTML tag starting at the scan position. A bracket that does not open a
    # tag or a comment, such as the one in "Ratio < 2 > 1", stays as text.
    TAG = %r{\G</?[A-Za-z][A-Za-z0-9-]*(?:\s[^<>]*)?/?>}
    COMMENT_OPEN = '<!--'
    COMMENT_CLOSE = '-->'

    def self.strip(value)
      collapse_space(drop_tags(decode_entities(drop_tags(value.to_s))))
    end

    def self.decode_entities(text)
      CGI.unescapeHTML(CGI.unescapeHTML(text))
    end

    def self.drop_tags(text)
      output = +''
      last_close = text.rindex(COMMENT_CLOSE)
      cursor = 0
      cursor = copy_until_tag(text, output, cursor, last_close) until cursor.nil?
      output
    end

    def self.copy_until_tag(text, output, cursor, last_close)
      open = text.index('<', cursor)
      return append_rest(output, text, cursor) if open.nil?

      output << text[cursor...open]
      tag_end = tag_end(text, open, last_close)
      return copy_bracket(output, open) if tag_end.nil?

      output << ' '
      tag_end
    end

    # The index just past the tag or comment at +open+, or nil when none starts
    # there. +last_close+ keeps an unclosed comment from rescanning the text.
    def self.tag_end(text, open, last_close)
      if text[open, COMMENT_OPEN.length] == COMMENT_OPEN
        return if last_close.nil? || last_close < open + COMMENT_OPEN.length

        return text.index(COMMENT_CLOSE, open + COMMENT_OPEN.length) + COMMENT_CLOSE.length
      end

      TAG.match(text, open)&.end(0)
    end

    def self.copy_bracket(output, open)
      output << '<'
      open + 1
    end

    def self.append_rest(output, text, cursor)
      output << text[cursor..]
      nil
    end

    def self.collapse_space(text)
      text.split.join(' ')
    end

    private_class_method :decode_entities, :drop_tags, :copy_until_tag, :tag_end,
                         :copy_bracket, :append_rest, :collapse_space
  end
end
