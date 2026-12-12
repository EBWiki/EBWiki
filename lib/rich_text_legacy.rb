# frozen_string_literal: true

# Re-insert legacy CKEditor markup that Trix drops when a case field is saved.
module RichTextLegacy
  PRESERVE_SELECTORS = 'img, table, u'

  def self.restore_stripped_from_database(record, *attributes)
    return unless record.persisted?

    attributes.flatten.each do |attribute|
      next unless record.will_save_change_to_attribute?(attribute)

      html_was = record.attribute_in_database(attribute)
      html_now = record.public_send(attribute)
      next if html_was.blank? || html_now.blank?

      record.public_send("#{attribute}=", merge(html_was, html_now))
    end
  end

  def self.merge(html_was, html_now)
    was = Nokogiri::HTML.fragment(html_was.to_s)
    now = Nokogiri::HTML.fragment(html_now.to_s)

    was.css(PRESERVE_SELECTORS).each do |node|
      next if legacy_node_present?(now, node)

      now.add_child(node.dup)
    end

    now.to_html
  end

  def self.legacy_node_present?(doc, node)
    return image_present?(doc, node['src']) if node.name == 'img'
    return table_present?(doc, node) if node.name == 'table'
    return underline_present?(doc, node.text) if node.name == 'u'

    false
  end

  def self.image_present?(doc, src)
    src.present? && doc.css('img').any? { |image| image['src'] == src }
  end

  def self.table_present?(doc, node)
    doc.css('table').any? { |table| table.to_html == node.to_html }
  end

  def self.underline_present?(doc, text)
    doc.css('u').any? { |underline| underline.text == text }
  end
end
