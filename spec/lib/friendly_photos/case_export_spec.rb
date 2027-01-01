# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require_relative 'people_report_helpers'

RSpec.describe FriendlyPhotos::CaseExport do
  include PeopleReportHelpers

  it 'reads its own lines back out of a noisy log, once per case' do
    line = described_class.line(case_record)
    log = "booting\n2026-12-12 #{line}\n#{line}\nnot json EBWIKI_CASE\t{oops\n#{described_class.done_line(1)}\n"
    records = described_class.parse(log, source: 'production')
    expect(records.map(&:case_id)).to eq([1])
    expect(records.first.source).to eq('production')
    expect(described_class.expected_count(log)).to eq(1)
  end

  it 'returns nil when the export never finished' do
    expect(described_class.expected_count(described_class.line(case_record))).to be_nil
  end

  describe '.read_file' do
    it 'reads a UTF-8 export and warns when cases are missing' do
      Dir.mktmpdir do |dir|
        path = File.join(dir, 'export.log')
        line = described_class.line(case_record(subject_names: ['José Núñez']))
        File.write(path, "#{line}\n#{described_class.done_line(2)}\n", encoding: Encoding::UTF_8)
        err = StringIO.new

        records = described_class.read_file(path, source: 'staging', err: err)

        expect(records.first.subject_names).to eq(['José Núñez'])
        expect(err.string).to eq("warning: staging export says 2 cases, read 1\n")
      end
    end
  end
end
