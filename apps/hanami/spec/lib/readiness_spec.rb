# frozen_string_literal: true

require "stringio"

RSpec.describe EbWiki::Readiness do
  it "reports postgres down without copying the database error text" do
    connection = Class.new {
      def [](_sql)
        raise "password=super-secret"
      end
    }.new
    original = $stdout
    $stdout = StringIO.new

    payload = described_class.call(checks: {"postgres" => described_class::PostgresCheck.new(connection: connection)})

    expect(payload[:status]).to eq("down")
    expect(payload[:checks]["postgres"][:status]).to eq("down")
    expect($stdout.string).to include("readiness_check_failed")
    expect($stdout.string).not_to include("super-secret")
  ensure
    $stdout = original
  end
end
