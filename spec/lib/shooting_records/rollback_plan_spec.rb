# frozen_string_literal: true

require 'rails_helper'
require 'shooting_records'

RSpec.describe ShootingRecords::RollbackPlan, versioning: true do
  let!(:ohio) { create(:state_ohio) }
  let(:columns) { ShootingRecords::Comparison::REPORT_COLUMNS.join(',') }

  before do
    Geocoder::Lookup::Test.set_default_stub([{ 'latitude' => 39.76, 'longitude' => -84.19 }])
    PaperTrail.request.whodunnit = nil
  end

  after { Geocoder::Lookup::Test.set_default_stub(nil) }

  def import(run_id, *names, first_month: 1)
    # One month apart, so no row looks like the same incident as another.
    rows = names.each_with_index.map do |n, i|
      "#{n},2024-#{format('%02d', i + first_month)}-01,Dayton,OH,,https://e.org/#{n.tr(' ', '-')},S,missing,,x,import"
    end
    ShootingRecords::Importer.new("#{columns}\n#{rows.join("\n")}", write: true,
                                                                   today: Date.new(2026, 12, 12),
                                                                   run_id: run_id).call
  end

  it 'lists only this run, and separates cases that gained comments or edits' do
    import('run-a', 'Cat Doe', 'Dan Eve', 'Ed Fox')
    import('run-b', 'Flo Gee', 'Gus Ho', 'Hy Ivy', 'Ida Jo')
    commented = Case.find_by!(title: 'Dan Eve')
    create(:comment, commentable: commented)
    edited = Case.find_by!(title: 'Ed Fox')
    edited.update!(overview: 'A volunteer added detail.', summary: 'Added detail')

    plan = described_class.new('run-a')
    expect(plan.entries.map(&:title)).to contain_exactly('Cat Doe', 'Dan Eve', 'Ed Fox')
    expect(plan.untouched.map(&:title)).to eq(['Cat Doe'])
    expect(plan.touched.map { |e| [e.title, e.comments, e.edits] })
      .to contain_exactly(['Dan Eve', 1, 0], ['Ed Fox', 0, 1])
  end

  it 'ignores a case a signed-in user created with the same summary' do
    PaperTrail.request.whodunnit = '42'
    create(:case, title: 'Gail Ho', state: ohio,
                  summary: ShootingRecords::Importer.summary_for('run-a'))
    PaperTrail.request.whodunnit = nil
    expect(described_class.new('run-a').entries).to be_empty
  end

  it 'counts subject, link, agency and summary-only changes as edits, even right after import' do
    import('run-c', 'Jan Ko', 'Kim Lu', 'Lou Ma', 'Max Ng', 'Ned Oh', 'Ona Pi')
    # No time passes: these land within the same second as the import.
    Case.find_by!(title: 'Kim Lu').subjects.first.update!(age: 41)
    Case.find_by!(title: 'Lou Ma').update!(summary: 'Summary-only save')
    Case.find_by!(title: 'Max Ng').links.create!(url: 'https://e.org/more', title: 'More')
    CaseAgency.create!(case: Case.find_by!(title: 'Ned Oh'), agency: create(:agency, state: ohio))
    Case.find_by!(title: 'Ona Pi').links.first.update!(title: 'Renamed')

    plan = described_class.new('run-c')
    expect(plan.untouched.map(&:title)).to eq(['Jan Ko'])
    expect(plan.touched.map(&:title))
      .to contain_exactly('Kim Lu', 'Lou Ma', 'Max Ng', 'Ned Oh', 'Ona Pi')
  end

  it 'counts MPV photo review rows as later work and refuses to delete the case' do
    import('run-mpv', 'Pia Wu', 'Quin Xu')
    reviewed = Case.find_by!(title: 'Quin Xu')
    review = CaseMpvPhotoReview.create!(case: reviewed, mpv_name: 'Quin Xu', mpv_state: 'OH',
                                        victim_image_url: 'https://e.org/quin.jpg',
                                        match_detail: 'exact match', status: 'pending')

    plan = described_class.new('run-mpv')
    expect(plan.touched.map(&:title)).to eq(['Quin Xu'])

    result = plan.delete_untouched!(expected_ids: [Case.find_by!(title: 'Pia Wu').id, reviewed.id],
                                    write: true)
    expect(result[:refused]).to eq([reviewed.id])
    expect(CaseMpvPhotoReview.exists?(review.id)).to be(true)
  end

  it 'lists every run with its case count' do
    import('run-a', 'Ola Pe', 'Pat Qi')
    import('run-b', 'Quinn Ra', first_month: 6)
    expect(described_class.runs).to eq('run-a' => 2, 'run-b' => 1)
  end

  describe '#delete_untouched!' do
    before { import('run-d', 'Ray Su', 'Sam Te', 'Tia Ul', first_month: 7) }

    let(:ids) { Case.where(title: ['Ray Su', 'Sam Te', 'Tia Ul']).order(:id).pluck(:id) }

    it 'deletes nothing on a dry run' do
      result = nil
      expect { result = described_class.new('run-d').delete_untouched!(expected_ids: ids) }
        .not_to(change(Case, :count))
      expect(result[:deleted]).to eq(ids)
    end

    it 'rejects malformed run-file case IDs without deleting anything' do
      expect do
        described_class.new('run-d').delete_untouched!(expected_ids: ["#{ids.first}abc"],
                                                       write: true)
      end.to raise_error(ArgumentError, /Invalid case ID in run file/)
      expect(Case.where(id: ids).count).to eq(3)
    end

    it 'rechecks each case and refuses ones with later work or missing from the run file' do
      commented = Case.find_by!(title: 'Sam Te')
      comment = create(:comment, commentable: commented)
      ray_id = Case.find_by!(title: 'Ray Su').id
      tia_id = Case.find_by!(title: 'Tia Ul').id

      result = described_class.new('run-d').delete_untouched!(expected_ids: ids - [tia_id],
                                                               write: true)

      expect(result[:deleted]).to eq([ray_id])
      expect(Case.exists?(ray_id)).to be(false)
      expect(Case.where(title: %w[Sam\ Te Tia\ Ul]).count).to eq(2)
      expect(Comment.exists?(comment.id)).to be(true)
      expect(result[:refused]).to contain_exactly(commented.id, tia_id)
    end
  end
end
