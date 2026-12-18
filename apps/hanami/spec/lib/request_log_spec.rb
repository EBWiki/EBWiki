# frozen_string_literal: true

require "stringio"

RSpec.describe EbWiki::RequestLog do
  def logged
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end

  it "records the path and status and leaves the query string out" do
    app = ->(_env) { [200, {"content-type" => "text/plain"}, ["ok"]] }
    output = logged { described_class.new(app).call(env) }

    expect(output).to include('"path":"/cases/walter-scott"')
    expect(output).to include('"status":200')
    expect(output).not_to include("super-secret")
    expect(output).not_to include("reader@example.test")
  end

  it "reports a failed request and still raises" do
    app = ->(_env) { raise "token=super-secret" }
    original = $stdout
    buffer = StringIO.new
    $stdout = buffer

    expect {
      described_class.new(app).call(env)
    }.to raise_error(RuntimeError, "token=super-secret")

    expect(buffer.string).to include('"status":500')
    expect(buffer.string).to include("RuntimeError")
    expect(buffer.string).not_to include("super-secret")
  ensure
    $stdout = original
  end

  def env
    {
      "REQUEST_METHOD" => "GET",
      "PATH_INFO" => "/cases/walter-scott",
      "QUERY_STRING" => "password=super-secret&email=reader@example.test"
    }
  end
end
