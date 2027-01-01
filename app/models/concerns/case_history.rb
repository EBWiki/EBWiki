# frozen_string_literal: true

# A case's edit history. Each row's comment is the editor's summary, and rows
# are CaseVersion records, which keep ordinary edits and photo choices under
# separate limits.
module CaseHistory
  extend ActiveSupport::Concern

  included do
    has_paper_trail ignore: [:summary], meta: { comment: :edit_summary },
                    versions: { class_name: 'CaseVersion' }

    # Set for one save to give its history row a comment other than the
    # editor's summary, such as a reviewed-photo choice. Never stored on the case.
    attr_accessor :history_comment
  end

  def edit_summary
    history_comment.presence || summary
  end
end
