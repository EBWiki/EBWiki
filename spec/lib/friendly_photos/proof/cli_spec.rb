# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require_relative 'proof_helpers'
require_relative '../image_bytes_helpers'

RSpec.describe FriendlyPhotos::Proof::Cli do
  include ProofHelpers
  include ImageBytesHelpers

  let(:out) { StringIO.new }
  let(:err) { StringIO.new }

  def run_cli(dir, fetcher: ProofHelpers::FakeImageFetcher.new, shooter: ProofHelpers::FakeScreenshotter.new)
    news = File.join(dir, 'news.csv')
    images = File.join(dir, 'images.csv')
    write_csv(news, ProofHelpers::NEWS_HEADERS, [news_row('Aaron Brandon', 'found'), news_row('Jane Doe', 'unsure'),
                                   news_row('Kerry Bounsom', 'flagged_only', flagged_scene_or_injury: 'yes')])
    write_csv(images, ProofHelpers::IMAGE_HEADERS, [image_row('Brian Penton')])
    code = described_class.call(['--news', news, '--images', images, '--work', File.join(dir, 'work'),
                                 '--out', File.join(dir, 'proof')],
                                out: out, err: err, fetcher: fetcher, screenshotter: shooter)
    [code, shooter]
  end

  it 'writes one contact sheet per group and a summary of what loaded' do
    Dir.mktmpdir do |dir|
      fetcher = ProofHelpers::FakeImageFetcher.new('https://news.example.com/J.jpg' => 'http_403')
      code, shooter = run_cli(dir, fetcher: fetcher)

      expect(code).to eq(0)
      expect(Dir.children(File.join(dir, 'proof')).sort)
        .to eq(%w[free_check.png news_check.png news_sure.png review_only.png summary.json])
      summary = JSON.parse(File.read(File.join(dir, 'proof', 'summary.json')))
      expect(summary['news_sure']).to include('people' => 1, 'photos_shown' => 1, 'failed' => {})
      expect(summary['news_check']).to include('photos_shown' => 0, 'failed' => { 'http_403' => 1 })
      expect(summary['review_only']).to include('people' => 1, 'photos_shown' => 0, 'not_shown' => 1)
      expect(shooter.calls.map { |call| call[:width] }.uniq).to eq([1200])
      expect(fetcher.asked).not_to include(a_string_matching(/K\.jpg/))
    end
  end

  it 'counts shown photos too small for the 250x250 case photo' do
    Dir.mktmpdir do |dir|
      fetcher = ProofHelpers::FakeImageFetcher.new
      fetcher.bodies['https://news.example.com/A.jpg'] = png_bytes(180, 220)
      fetcher.bodies['https://live.staticflickr.com/1/a.jpg'] = png_bytes(800, 600)
      run_cli(dir, fetcher: fetcher)
      summary = JSON.parse(File.read(File.join(dir, 'proof', 'summary.json')))

      expect(summary['news_sure']).to include('photos_shown' => 1, 'too_small' => 1)
      expect(summary['free_check']).to include('photos_shown' => 1, 'too_small' => 0)
    end
  end

  it 'puts the downloaded photo on the sheet it screenshots' do
    Dir.mktmpdir do |dir|
      _code, shooter = run_cli(dir)
      html = File.read(shooter.calls.first[:html_path])

      expect(html).to include('Aaron Brandon', '<img src="000.png"')
    end
  end

  it 'explains a missing argument' do
    expect(described_class.call([], out: out, err: err, fetcher: ProofHelpers::FakeImageFetcher.new,
                                    screenshotter: ProofHelpers::FakeScreenshotter.new)).to eq(2)
    expect(err.string).to include('give --news and --images')
  end
end
