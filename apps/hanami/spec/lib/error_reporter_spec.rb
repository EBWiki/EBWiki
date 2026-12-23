# frozen_string_literal: true

require "stringio"

RSpec.describe EbWiki::ErrorReporter do
  it "does nothing when no DSN is configured" do
    expect(described_class.install!(env: {})).to be false
    expect(described_class.capture(StandardError.new("hidden"), env: {})).to be false
  end

  it "configures Sentry without personal data when a DSN is present" do
    require "sentry-ruby"
    captured = nil
    allow(Sentry).to receive(:init) { |&block|
      captured = Sentry::Configuration.new
      block.call(captured)
    }

    configured = described_class.install!(
      env: {"SENTRY_DSN" => "https://public@o0.ingest.sentry.io/0", "HANAMI_ENV" => "test"}
    )

    expect(configured).to be true
    expect(captured.send_default_pii).to be false
    expect(captured.traces_sample_rate).to eq(0.0)
  end

  it "logs a reporter failure without the original exception text" do
    client = Class.new {
      def capture_exception(_exception)
        raise "dsn=super-secret"
      end
    }.new
    original = $stdout
    $stdout = StringIO.new

    reported = described_class.capture(
      RuntimeError.new("case secret text"),
      env: {"SENTRY_DSN" => "https://public@o0.ingest.sentry.io/0"},
      client: client
    )
    output = $stdout.string

    expect(reported).to be false
    expect(output).to include("error_reporter_failed")
    expect(output).to include("RuntimeError")
    expect(output).not_to include("super-secret")
    expect(output).not_to include("case secret text")
  ensure
    $stdout = original
  end
end
