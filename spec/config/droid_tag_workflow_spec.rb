# frozen_string_literal: true

require 'rails_helper'

# Droid posts a placeholder comment when asked for a review. That comment starts
# another run of this workflow. Its job is skipped because it ignores bot comments,
# but a workflow-level concurrency group with cancel-in-progress still cancels the
# review that is already running. Concurrency on the job is evaluated only when the
# job runs, so a skipped run never joins the group.
RSpec.describe '.github/workflows/droid.yml' do
  subject(:workflow) { YAML.safe_load(Rails.root.join('.github/workflows/droid.yml').read) }

  let(:job_concurrency) { workflow.dig('jobs', 'droid', 'concurrency') }

  it 'has no workflow-level concurrency group' do
    expect(workflow).not_to have_key('concurrency')
  end

  it 'groups runs per pull request on the droid job' do
    expect(job_concurrency['group']).to eq(
      '${{ github.workflow }}-${{ github.event.issue.number || github.event.pull_request.number }}'
    )
  end

  it 'never cancels a review that is already running' do
    expect(job_concurrency['cancel-in-progress']).to be(false)
  end
end
