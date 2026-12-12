# frozen_string_literal: true

require 'attribute_sanitizer'
require 'blank_rich_text'
require 'rich_text_legacy'

# base class for ActiveRecord objects
class ApplicationRecord < ActiveRecord::Base
  self.abstract_class = true

  extend AttributeSanitizer
  extend BlankRichText
end
