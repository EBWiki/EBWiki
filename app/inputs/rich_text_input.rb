# frozen_string_literal: true

# Rich text field for simple_form: a hidden input that a Trix editor writes to.
# The column keeps storing plain HTML, so no Action Text tables are involved.
class RichTextInput < SimpleForm::Inputs::Base
  def input(wrapper_options = nil)
    options = merge_wrapper_options(input_html_options, wrapper_options)
    input_id = options[:id] || @builder.field_id(attribute_name)
    stored_html = object.public_send(attribute_name)
    data = (options[:data] || {}).merge(original_html: stored_html)

    @builder.hidden_field(attribute_name,
                          options.merge(id: input_id, data: data)) + editor_tag(input_id)
  end

  private

  def editor_tag(input_id)
    template.content_tag('trix-editor', '',
                         input: input_id, class: 'trix-content', 'aria-label': editor_label)
  end

  def editor_label
    object.class.human_attribute_name(attribute_name)
  end
end
