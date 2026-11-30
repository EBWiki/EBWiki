# frozen_string_literal: true

RSpec.describe EbWiki::SchemaLoad do
  it "does not run SQL against a database outside the preview names" do
    called = false
    runner = ->(*) { called = true }

    expect {
      described_class.call("postgres://postgres:super-secret@127.0.0.1:5432/ebwiki_development", runner: runner)
    }.to raise_error(EbWiki::DatabaseGuard::RemoteDatabaseError)

    expect(called).to be false
  end

  it "loads SQL only after the database name is allowed" do
    seen = nil
    runner = ->(url, path) { seen = [url, path] }
    url = "postgres://postgres@127.0.0.1:5432/ebwiki_hanami_test"

    described_class.call(url, runner: runner)

    expect(seen).to eq([url, described_class.schema_path])
  end
end
