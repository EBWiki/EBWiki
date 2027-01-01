# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::TileLayerSettings do
  describe '.from_env' do
    it 'defaults to the OpenStreetMap tile server and credit' do
      settings = described_class.from_env({})

      expect(settings.url_template).to eq('https://tile.openstreetmap.org/{z}/{x}/{y}.png')
      expect(settings.attribution_html).to include('https://www.openstreetmap.org/copyright')
      expect(settings.attribution_html).to include('OpenStreetMap</a> contributors')
    end

    it 'uses CASE_MAP_TILE_URL and CASE_MAP_TILE_ATTRIBUTION when set' do
      settings = described_class.from_env(
        'CASE_MAP_TILE_URL' => 'https://tiles.example.com/{z}/{x}/{y}.png',
        'CASE_MAP_TILE_ATTRIBUTION' => 'Example tiles'
      )

      expect(settings.url_template).to eq('https://tiles.example.com/{z}/{x}/{y}.png')
      expect(settings.attribution_html).to eq('Example tiles')
    end

    it 'preserves trusted credit HTML in CASE_MAP_TILE_ATTRIBUTION for another host' do
      credit = '&copy; <a href="https://tiles.example.com/copyright">Example Maps</a>'
      settings = described_class.from_env(
        'CASE_MAP_TILE_URL' => 'https://tiles.example.com/{z}/{x}/{y}.png',
        'CASE_MAP_TILE_ATTRIBUTION' => credit
      )

      expect(settings.attribution_html).to eq(credit)
    end

    it 'keeps the OpenStreetMap credit when only the URL is set' do
      settings = described_class.from_env('CASE_MAP_TILE_URL' => 'https://tiles.example.com/{z}/{x}/{y}.png')

      expect(settings.attribution_html).to eq(described_class::DEFAULT_ATTRIBUTION)
    end

    it 'keeps the OpenStreetMap credit for OpenStreetMap tiles, whatever the attribution setting says' do
      settings = described_class.from_env(
        'CASE_MAP_TILE_URL' => described_class::DEFAULT_URL,
        'CASE_MAP_TILE_ATTRIBUTION' => 'Someone else'
      )

      expect(settings.attribution_html).to eq(described_class::DEFAULT_ATTRIBUTION)
    end

    it 'treats a blank CASE_MAP_TILE_URL as unset' do
      expect(described_class.from_env('CASE_MAP_TILE_URL' => ' ')).to eq(described_class.default)
    end
  end

  describe '.new' do
    it 'keeps the OpenStreetMap credit on any OpenStreetMap tile host' do
      settings = described_class.new(url_template: 'https://a.tile.openstreetmap.org/{z}/{x}/{y}.png',
                                     attribution_html: 'Someone else')

      expect(settings.attribution_html).to eq(described_class::DEFAULT_ATTRIBUTION)
      expect(settings).to be_openstreetmap
    end

    it 'keeps the OpenStreetMap credit when the tile host ends with a dot' do
      settings = described_class.new(url_template: 'https://tile.openstreetmap.org./{z}/{x}/{y}.png',
                                     attribution_html: 'Someone else')

      expect(settings.attribution_html).to eq(described_class::DEFAULT_ATTRIBUTION)
    end

    it 'lets another https host replace the credit' do
      settings = described_class.new(url_template: 'https://tiles.example.com/{z}/{x}/{y}.png',
                                     attribution_html: 'Example tiles')

      expect(settings.attribution_html).to eq('Example tiles')
      expect(settings).not_to be_openstreetmap
    end

    it 'does not mistake a look-alike host for OpenStreetMap' do
      settings = described_class.new(url_template: 'https://tile.notopenstreetmap.org/{z}/{x}/{y}.png',
                                     attribution_html: 'Look-alike tiles')

      expect(settings.attribution_html).to eq('Look-alike tiles')
    end

    it 'counts only openstreetmap.org and its subdomains as OpenStreetMap' do
      settings = described_class.new(url_template: 'https://openstreetmap.org.example.com/{z}/{x}/{y}.png',
                                     attribution_html: 'Look-alike tiles')

      expect(settings).not_to be_openstreetmap
    end

    it 'refuses a path on this site, as only https:// addresses are allowed' do
      expect do
        described_class.new(url_template: '/tiles/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, %r{https://})
    end

    it 'refuses an http:// template' do
      expect do
        described_class.new(url_template: 'http://tile.example.com/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /https/)
    end

    it 'refuses a protocol-relative template' do
      expect do
        described_class.new(url_template: '//tile.example.com/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate)
    end

    it 'refuses a template missing a placeholder' do
      expect do
        described_class.new(url_template: 'https://tile.example.com/{z}/{x}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /\{y\}/)
    end

    it 'rejects a backslash, which a browser reads as a slash and so as another host' do
      expect do
        described_class.new(url_template: '/\\tiles.example/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /backslash/)
    end

    it 'rejects #, since browsers never send the tile numbers that follow it' do
      ['/tiles.png#{z}/{x}/{y}', 'https://tiles.example/{z}/{x}/{y}.png#{r}',
       'https://tiles.example/x.png?v=1#/{z}/{x}/{y}'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /#/), template.inspect
      end
    end

    it 'rejects tabs, newlines and spaces, which a browser strips or encodes' do
      ["https://tiles.example/\t{z}/{x}/{y}.png", "https://tiles.example\n/{z}/{x}/{y}.png",
       'https://tiles.example/my tiles/{z}/{x}/{y}.png'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /spaces/), template.inspect
      end
    end

    it 'rejects a placeholder Leaflet cannot fill, which would stop the map drawing' do
      expect do
        described_class.new(url_template: 'https://tiles.example/{z}/{x}/{y}/{token}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /placeholder Leaflet cannot fill/)
    end

    it 'accepts every placeholder Leaflet fills in' do
      template = 'https://tiles.example/{s}/{z}/{x}/{y}{r}.png?flipped={-y}'

      expect(described_class.new(url_template: template, attribution_html: '').url_template).to eq(template)
    end

    it 'rejects a template that expands to an address with no host' do
      expect do
        described_class.new(url_template: 'https://:443/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /host/)
    end

    it 'rejects credentials before the host' do
      expect do
        described_class.new(url_template: 'https://user:secret@tiles.example/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /host/)
    end

    it 'rejects {r} in the host name, where a high-density screen would turn it into credentials' do
      expect do
        described_class.new(url_template: 'https://tiles{r}.example/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /host/)
    end

    it 'rejects {r} where it would end the host name' do
      expect do
        described_class.new(url_template: 'https://tiles.example{r}/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /host/)
    end

    it 'rejects a port browsers refuse' do
      expect do
        described_class.new(url_template: 'https://tiles.example:70000/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /host/)
    end

    it 'rejects a port in range that browsers block, such as X11 on 6000 or SMTP on 25' do
      [6000, 25, 10_080].each do |port|
        template = "https://tiles.example:#{port}/{z}/{x}/{y}.png"
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /host/), template.inspect
      end
    end

    it 'rejects a host that browsers read as an invalid IPv4 address' do
      ['https://192.168.1.256/{z}/{x}/{y}.png', 'https://tiles.256/{z}/{x}/{y}.png'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /host/), template.inspect
      end
    end

    it 'rejects a percent-encoded host and a future address format, which browsers refuse' do
      ['https://tiles.%32%35%36/{z}/{x}/{y}.png', 'https://[v1.example]/{z}/{x}/{y}.png'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /host/), template.inspect
      end
    end

    it 'accepts a bracketed IPv6 host' do
      settings = described_class.new(url_template: 'https://[2001:db8::1]/{z}/{x}/{y}.png', attribution_html: '')

      expect(settings.url_template).to eq('https://[2001:db8::1]/{z}/{x}/{y}.png')
    end

    it 'rejects port 0' do
      expect do
        described_class.new(url_template: 'https://tiles.example:0/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /host/)
    end

    it 'rejects a port built from a placeholder, which could leave the valid range at some zooms' do
      ['https://tiles.example:6553{z}/{z}/{x}/{y}.png', 'https://tiles.example:{s}/{z}/{x}/{y}.png',
       'https://[::1]:8{r}/{z}/{x}/{y}.png'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /port/), template.inspect
      end
    end

    it 'rejects an explicitly empty port on a domain or bracketed IPv6 host' do
      ['https://tiles.example:/{z}/{x}/{y}.png', 'https://[2001:db8::1]:/{z}/{x}/{y}.png'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /port/), template.inspect
      end
    end

    it 'rejects tile numbers in the host, which could grow past what the host allows at some zooms' do
      ['https://[2001:db8::{x}]/{z}/{x}/{y}.png', 'https://t{z}.tiles.example/{z}/{x}/{y}.png',
       'https://{y}.tiles.example/{z}/{x}/{y}.png', 'https://a{-y}.tiles.example/{z}/{x}/{-y}.png'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /host must not contain/), template.inspect
      end
    end

    it 'accepts tile numbers in the query string after a fixed host' do
      template = 'https://tiles.example/tile?z={z}&x={x}&y={y}'

      expect(described_class.new(url_template: template, attribution_html: '').url_template).to eq(template)
    end

    it 'rejects {s} in the host, which would spread tiles over several hosts' do
      ['https://{s}.tiles.example/{z}/{x}/{y}.png', 'https://{s}.tiles.example:8443/{z}/{x}/{y}.png',
       'https://tiles.ex{s}mple/{z}/{x}/{y}.png'].each do |template|
        expect { described_class.new(url_template: template, attribution_html: '') }
          .to raise_error(described_class::InvalidTemplate, /host must not contain/), template.inspect
      end
    end

    it 'accepts an explicit port browsers allow' do
      template = 'https://tiles.example:8443/{z}/{x}/{y}.png'

      expect(described_class.new(url_template: template, attribution_html: '').url_template).to eq(template)
    end

    it 'rejects a template that is not a valid address once expanded' do
      expect do
        described_class.new(url_template: 'https://tiles.ex|ample/{z}/{x}/{y}.png', attribution_html: '')
      end.to raise_error(described_class::InvalidTemplate, /host/)
    end

    it 'is an ArgumentError, so callers can rescue it generally' do
      expect(described_class::InvalidTemplate.ancestors).to include(ArgumentError)
    end
  end

  describe '.from_env_or_default' do
    let(:logger) { instance_double(Logger, warn: nil) }
    let(:error_reporter) { double('error reporter', report: nil) }

    it 'uses a valid setting as is' do
      settings = described_class.from_env_or_default({ 'CASE_MAP_TILE_URL' => 'https://t.example/{z}/{x}/{y}.png' },
                                                     logger: logger, error_reporter: error_reporter)

      expect(settings.url_template).to eq('https://t.example/{z}/{x}/{y}.png')
      expect(error_reporter).not_to have_received(:report)
    end

    it 'falls back to OpenStreetMap for a placeholder Leaflet cannot fill' do
      settings = described_class.from_env_or_default({ 'CASE_MAP_TILE_URL' => 'https://t.example/{z}/{x}/{y}.png?q={foo}' },
                                                     logger: logger, error_reporter: error_reporter)

      expect(settings).to eq(described_class.default)
    end

    it 'falls back to OpenStreetMap for a template with no host' do
      settings = described_class.from_env_or_default({ 'CASE_MAP_TILE_URL' => 'https://:443/{z}/{x}/{y}.png' },
                                                     logger: logger, error_reporter: error_reporter)

      expect(settings).to eq(described_class.default)
      expect(logger).to have_received(:warn).with(/host/)
    end

    it 'falls back to OpenStreetMap for a template with an empty port' do
      settings = described_class.from_env_or_default({ 'CASE_MAP_TILE_URL' => 'https://tiles.example:/{z}/{x}/{y}.png' },
                                                     logger: logger, error_reporter: error_reporter)

      expect(settings).to eq(described_class.default)
      expect(logger).to have_received(:warn).with(/port/)
      expect(error_reporter).to have_received(:report)
        .with(an_instance_of(described_class::InvalidTemplate), handled: true, severity: :warning)
    end

    it 'falls back to OpenStreetMap for a setting with broken text' do
      broken = "tiles \xFF"
      url = 'https://t.example/{z}/{x}/{y}.png'

      [{ 'CASE_MAP_TILE_URL' => broken },
       { 'CASE_MAP_TILE_URL' => url, 'CASE_MAP_TILE_ATTRIBUTION' => broken }].each do |env|
        settings = described_class.from_env_or_default(env, logger: logger, error_reporter: error_reporter)

        expect(settings).to eq(described_class.default)
      end
      expect(logger).to have_received(:warn).with(/CASE_MAP_TILE_URL is not valid UTF-8/)
      expect(logger).to have_received(:warn).with(/CASE_MAP_TILE_ATTRIBUTION is not valid UTF-8/)
    end

    it 'falls back to OpenStreetMap and reports an unusable setting' do
      settings = described_class.from_env_or_default({ 'CASE_MAP_TILE_URL' => 'http://tiles.example/{z}/{x}/{y}.png' },
                                                     logger: logger, error_reporter: error_reporter)

      expect(settings).to eq(described_class.default)
      expect(logger).to have_received(:warn).with(/CASE_MAP_TILE_URL ignored/)
      expect(error_reporter).to have_received(:report)
        .with(an_instance_of(described_class::InvalidTemplate), handled: true, severity: :warning)
    end

    # The address can carry a provider token, so neither the log nor the error report may repeat
    # any part of a refused one.
    describe 'what it says about a refused CASE_MAP_TILE_URL' do
      let(:warnings) { [] }
      let(:reports) { [] }

      def refuse(url)
        allow(logger).to receive(:warn) { |message| warnings << message }
        allow(error_reporter).to receive(:report) { |error, **| reports << error }

        settings = described_class.from_env_or_default({ 'CASE_MAP_TILE_URL' => url },
                                                       logger: logger, error_reporter: error_reporter)

        expect(settings).to eq(described_class.default)
        expect([warnings.size, reports.size]).to eq([1, 1])
        expect(reports.first.cause).to be_nil
      end

      def expect_silence_about(*texts)
        said = [warnings.first, reports.first.full_message(highlight: false)]

        texts.each { |text| said.each { |message| expect(message).not_to include(text) } }
      end

      it 'leaves out the text an unfinished placeholder runs into' do
        refuse('https://tiles.example/{z}/{x}/{y}.png?style={style&key=plain_key&scale={r}')

        expect_silence_about('plain_key', 'style', 'tiles.example')
      end

      it 'leaves out a mistyped token placeholder' do
        refuse('https://tiles.example/{z}/{x}/{y}.png?key={abc123}')

        expect_silence_about('abc123', 'tiles.example')
      end

      it 'leaves out credentials that a stray brace turns into a placeholder' do
        refuse('https://{made_up_user:made_up_password@tiles.example/{z}/{x}/{y}.png')

        expect_silence_about('made_up_user', 'made_up_password', 'tiles.example')
      end

      it 'leaves out credentials written before the host' do
        refuse('https://made_up_user:made_up_password@tiles.example/{z}/{x}/{y}.png')

        expect_silence_about('made_up_user', 'made_up_password', 'tiles.example')
      end

      {
        'a space' => 'https://tiles.example/{z}/{x}/{y}.png?key=plain_key x',
        'a #' => 'https://tiles.example/{z}/{x}/{y}.png?key=plain_key#x',
        'http' => 'http://tiles.example/{z}/{x}/{y}.png?key=plain_key',
        'a placeholder as the port' => 'https://tiles.example:{z}/{z}/{x}/{y}.png?key=plain_key',
        'a port that is not a number' => 'https://tiles.example:plain_key/{z}/{x}/{y}.png',
        'a placeholder in the host' => 'https://plain_key{s}.example/{z}/{x}/{y}.png',
        'a missing tile number' => 'https://tiles.example/{z}/{x}.png?key=plain_key',
        'a host browsers refuse' => 'https://xn--plain_key.example/{z}/{x}/{y}.png'
      }.each do |fault, url|
        it "leaves out the setting when it is refused for #{fault}" do
          refuse(url)

          expect_silence_about('plain_key', 'tiles.example')
        end
      end
    end
  end
end
