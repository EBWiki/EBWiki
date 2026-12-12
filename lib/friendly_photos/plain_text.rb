# frozen_string_literal: true

require 'cgi'

module FriendlyPhotos
  module PlainText
    def self.strip(value)
      collapse_space(drop_tags(decode_entities(drop_tags(value.to_s))))
    end

    def self.decode_entities(text)
      CGI.unescapeHTML(CGI.unescapeHTML(text))
    end

    def self.drop_tags(text)
      output = +''
      cursor = 0
      cursor = copy_until_tag(text, output, cursor) until cursor.nil?
      output
    end

    def self.copy_until_tag(text, output, cursor)
      open = text.index('<', cursor)
      return append_rest(output, text, cursor) if open.nil?

      output << text[cursor...open]
      close = text.index('>', open + 1)
      return append_rest(output, text, open) if close.nil?

      output << ' '
      close + 1
    end

    def self.append_rest(output, text, cursor)
      output << text[cursor..]
      nil
    end

    def self.collapse_space(text)
      text.split.join(' ')
    end

    private_class_method :decode_entities, :drop_tags, :copy_until_tag, :append_rest,
                         :collapse_space
  end
end
