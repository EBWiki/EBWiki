# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MpvPhotoImport::RowProcessor do
  let(:report) { MpvPhotoImport::Report.new }
  let(:ohio) { create(:state, name: 'Ohio', ansi_code: 'OH') }
  let(:image_url) { 'https://example.com/photos/alice.jpg' }

  def mpv_row(image: image_url)
    MpvPhotoImport::Row.new(
      line_number: 2,
      raw: { 'name' => 'Alice Exact', 'date' => '2020-08-10', 'state' => 'OH', 'victim_image' => image,
             'source_url' => 'https://mappingpoliceviolence.org/alice' }
    )
  end

  def create_case(**attrs)
    create(:case, title: 'Alice Exact', date: Date.new(2020, 8, 10), state: ohio, **attrs)
  end

  def process(row = mpv_row)
    described_class.new(report: report).call(row)
  end

  before { allow_any_instance_of(Case).to receive(:geocode).and_return(true) }

  it 'links the photo on a single exact match' do
    alice = create_case

    process

    expect(alice.reload).to have_attributes(photo_url: image_url, photo_status: 'shown')
    expect(report.to_h).to include(auto_matched: 1, review_queue: 0, kept: 0)
  end

  %w[hidden removed].each do |status|
    it "leaves a #{status} photo alone on a rerun" do
      alice = create_case(photo_url: 'https://example.com/old.jpg', photo_status: status)

      process

      expect(alice.reload).to have_attributes(photo_url: 'https://example.com/old.jpg', photo_status: status)
      expect(CaseMpvPhotoReview.count).to eq(0)
      expect(report.to_h).to include(auto_matched: 0, kept: 1)
    end
  end

  it 'sends a different photo for a case that already shows one to review' do
    alice = create_case(photo_url: 'https://example.com/old.jpg', photo_status: 'shown')

    process

    expect(alice.reload.photo_url).to eq('https://example.com/old.jpg')
    review = CaseMpvPhotoReview.sole
    expect(review).to have_attributes(case_id: alice.id, victim_image_url: image_url)
    expect(JSON.parse(review.match_detail)).to include('replaces_photo' => true)
    expect(report.review_queue).to eq(1)
  end

  it 'counts the same photo already linked as kept' do
    create_case(photo_url: image_url, photo_status: 'shown')

    process

    expect(report.to_h).to include(auto_matched: 0, kept: 1)
  end

  it 'queues every case for review when two cases match exactly, and updates none' do
    first = create_case
    second = create_case

    process

    expect(first.reload.photo_url).to be_nil
    expect(second.reload.photo_url).to be_nil
    expect(CaseMpvPhotoReview.pluck(:case_id)).to contain_exactly(first.id, second.id)
    expect(CaseMpvPhotoReview.all.map { |r| JSON.parse(r.match_detail)['ambiguous'] }).to all(be(true))
    expect(report.to_h).to include(auto_matched: 0, review_queue: 1)
  end

  it 'does not add the same review row again on a rerun' do
    create_case
    create_case

    process
    process

    expect(CaseMpvPhotoReview.count).to eq(2)
    expect(report.to_h).to include(review_queue: 1, kept: 1)
  end

  it 'reviews instead of writing when the case date changes before the lock' do
    alice = create_case
    allow_any_instance_of(Case).to receive(:with_lock).and_wrap_original do |method, *args, &block|
      alice.update!(date: Date.new(2020, 8, 11))
      method.call(*args, &block)
    end

    process

    expect(alice.reload.photo_url).to be_nil
    expect(CaseMpvPhotoReview.count).to eq(1)
    expect(report.to_h).to include(auto_matched: 0, review_queue: 1)
  end

  it 'skips a row whose image is not an http url' do
    alice = create_case

    process(mpv_row(image: 'not-a-url'))

    expect(alice.reload.photo_url).to be_nil
    expect(CaseMpvPhotoReview.count).to eq(0)
    expect(report.to_h).to include(skipped: 1, auto_matched: 0, review_queue: 0)
  end

  it 'counts a concurrent duplicate review as kept' do
    create_case
    create_case
    allow(CaseMpvPhotoReview).to receive(:exists?).and_return(false)
    allow(CaseMpvPhotoReview).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique)

    process

    expect(CaseMpvPhotoReview.count).to eq(0)
    expect(report.to_h).to include(review_queue: 0, kept: 1)
  end

  it 'does not requeue a photo a reviewer already rejected' do
    alice = create_case(photo_url: 'https://example.com/old.jpg', photo_status: 'shown')
    process
    CaseMpvPhotoReview.sole.update!(status: 'rejected')

    process

    expect(CaseMpvPhotoReview.count).to eq(1)
    expect(alice.reload.photo_url).to eq('https://example.com/old.jpg')
  end
end
