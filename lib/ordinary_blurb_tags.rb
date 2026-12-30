# frozen_string_literal: true

# Removes ordinary formatting tags from a case blurb, and nothing else.
#
# A tag counts only when it is on the list below and written the usual way:
# <p>, <a href="...">, </p> or <br/>, with every opened tag closed in order.
# Anything else that starts with "<" (a bracketed address, <REDACTED>, a
# comment, a script, a half-written tag) means an editor has to look.
#
#   OrdinaryBlurbTags.remove('<p>Hello <b>world</b></p>') # => " Hello world "
#   OrdinaryBlurbTags.remove('<p>Call <name@example.org></p>') # => nil
module OrdinaryBlurbTags
  # These separate words on screen, so each leaves a space behind.
  BLOCK = %w[blockquote br div h1 h2 h3 h4 h5 h6 li ol p ul].freeze
  # These sit inside words, so nothing is left in their place.
  INLINE = %w[a b em i span strong u].freeze
  ALL = (BLOCK + INLINE).freeze

  ATTRIBUTE = /\s+[a-z][a-z0-9:_-]*\s*=\s*(?:"[^"<>]*"|'[^'<>]*')/i
  TAG = %r{<(?<closing>/)?(?<name>[a-z][a-z0-9]*)(?<attributes>(?:#{ATTRIBUTE})*)\s*(?<slash>/)?>}i

  # @param blurb [String] the stored blurb
  # @return [String, nil] the blurb without its tags, or nil for an editor
  def self.remove(blurb)
    open_tags = []
    text = blurb.gsub(TAG) do
      tag = Regexp.last_match
      name = tag[:name].downcase
      next tag[0] unless usual?(tag, name) && in_order?(tag, name, open_tags)

      BLOCK.include?(name) ? ' ' : ''
    end
    text unless text.include?('<') || open_tags.any?
  end

  # A listed tag with no stray parts: closing tags carry nothing, and only
  # <br/> closes itself.
  def self.usual?(tag, name)
    return false unless ALL.include?(name)
    return tag[:attributes].empty? && !tag[:slash] if tag[:closing]

    !tag[:slash] || name == 'br'
  end

  # Tracks open tags. A closing tag must match the last one opened.
  def self.in_order?(tag, name, open_tags)
    return open_tags.pop == name if tag[:closing]

    open_tags.push(name) unless name == 'br'
    true
  end

  private_class_method :usual?, :in_order?
end
