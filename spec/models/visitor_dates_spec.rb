# frozen_string_literal: true

require 'rails_helper'

RSpec.describe VisitorDates do
  let(:april_third) { Date.new(2026, 4, 3) }

  describe '.from_header' do
    {
      nil => 'mdy', '' => 'mdy', '*' => 'mdy', 'en' => 'mdy', 'en-US,en;q=0.9' => 'mdy',
      'es-US' => 'dmy', 'en-GB,en;q=0.9' => 'dmy', 'fr' => 'dmy', 'es-419' => 'dmy',
      'zh-Hant-HK' => 'dmy', 'zh-CN' => 'ymd', 'ja' => 'ymd', 'en-CA' => 'ymd',
      'fr;q=0.5, en-US;q=0.8' => 'mdy', 'en-US;q=0, en-GB' => 'dmy', '-' => 'mdy', '--, ;q=1' => 'mdy',
      '-, en-GB' => 'dmy', 'en-GB;Q=0, en-US' => 'mdy', 'en-GB;q=2, en-US' => 'mdy',
      'en-US;q=abc, en-GB;q=0.5' => 'dmy', 'en-GB;q =0, en-US;q=0.8' => 'mdy',
      'en-GB;q=0.5;q=1, en-US;q=0.8' => 'mdy', 'en-GB;, en-US;q=0.9' => 'mdy',
      'en-GB;q=1;;, en-US;q=0.9' => 'mdy', 'en-u-ca-gregory' => 'mdy',
      'en-GB-u-ca-gregory' => 'dmy', 'en-US-u-ca-iso8601' => 'ymd',
      'x-GB, en-US;q=0.9' => 'mdy', 'i-default, en-GB;q=0.9' => 'dmy',
      'en-GB-US, en-US;q=0.9' => 'mdy', 'zh-yue-HK' => 'dmy', 'en-x-GB' => 'mdy',
      'sr-Latn-RS' => 'dmy', 'ca-ES-valencia' => 'dmy',
      'es-PR' => 'mdy', 'es-PA' => 'mdy', 'es-MX' => 'dmy', 'fr-US' => 'dmy', 'zh-US' => 'ymd',
      'fil-US' => 'mdy', 'chr-US' => 'mdy', 'fa-IR' => 'ymd', 'fa' => 'ymd',
      'eu-ES' => 'ymd', 'ne-NP' => 'ymd', 'si-LK' => 'ymd', 'af' => 'ymd', 'en-ZA' => 'ymd',
      'zh-HK' => 'dmy', 'fa-AF' => 'mdy', 'tl-PH' => 'mdy', 'ky' => 'dmy', 'zz-CN' => 'dmy',
      'sd' => 'ymd', 'sd-Deva' => 'mdy', 'sd-deva-IN' => 'mdy', 'uz-Arab-AF' => 'ymd', 'uz' => 'dmy'
    }.each do |header, order|
      it "reads #{header.inspect} as #{order}" do
        expect(described_class.from_header(header).order).to eq(order)
      end
    end
  end

  describe 'writing and reading back' do
    { 'en-US' => '04/03/2026', 'en-GB' => '03/04/2026',
      'ja' => '2026-04-03' }.each do |header, text|
      it "writes April 3 as #{text} for #{header} and reads it back" do
        dates = described_class.from_header(header)

        expect(dates.date(april_third)).to eq(text)
        expect(Date.parse(dates.parse(text).to_s)).to eq(april_third)
      end
    end

    {
      'en-US' => 'April 3, 2026', 'en-CA' => 'April 3, 2026', 'en-GB' => '3 April 2026',
      'en-ZA' => '3 April 2026', 'eu-ES' => '2026 April 3', 'ja' => '2026 April 3',
      'zh-HK' => '2026 April 3', 'lv' => '3 April 2026'
    }.each do |header, text|
      it "writes the long date as #{text} for #{header}" do
        expect(described_class.from_header(header).long(april_third)).to eq(text)
      end
    end

    it 'keeps the long date order when a form was typed in another numeric order' do
      dates = described_class.from_header('en-CA').typed_in('dmy')

      expect(dates.date(april_third)).to eq('03/04/2026')
      expect(dates.long(april_third)).to eq('April 3, 2026')
      expect(described_class.from_header('en-CA').typed_in('ydm').order).to eq('ymd')
    end

    it 'writes each long date order' do
      expect(described_class.new('mdy').long(april_third)).to eq('April 3, 2026')
      expect(described_class.new('dmy').long(april_third)).to eq('3 April 2026')
      expect(described_class.new('ymd').long(april_third)).to eq('2026 April 3')
    end
  end

  describe '#parse' do
    it 'reads 04/03/2026 in the order given' do
      expect(described_class.new('mdy').parse('04/03/2026')).to eq(april_third)
      expect(described_class.new('dmy').parse('04/03/2026')).to eq(Date.new(2026, 3, 4))
    end

    it 'does not swap an impossible date to make it fit' do
      expect(described_class.new('mdy').parse('15/06/1990')).to be_nil
      expect(described_class.new('mdy').parse('02/30/1990')).to be_nil
      expect(described_class.new('mdy').parse('04/03/26')).to be_nil
    end

    it 'takes no year-last date on a year-first form' do
      expect(described_class.new('ymd').parse('04/03/2026')).to be_nil
    end

    it 'leaves year-month-day and written months for Rails to read' do
      ['2026-04-03', 'April 3, 2026', '3 April 2026', 'Apr 3 2026', ''].each do |text|
        expect(described_class.new('mdy').parse(text)).to eq(text)
      end
    end

    it 'reads a year-first long date the site shows to Japanese visitors' do
      expect(described_class.new('ymd').parse('2026 April 3')).to eq(april_third)
    end

    it 'takes no other text, which Rails would read day first' do
      ['04/03/2026 00:00', 'on 04/03/2026', '04 / 03 / 2026', '2026/04/03 x'].each do |text|
        expect(described_class.new('mdy').parse(text)).to be_nil
      end
    end
  end
end
