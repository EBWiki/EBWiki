# frozen_string_literal: true

RSpec.describe EbWiki::DatabaseGuard do
  it "allows the local preview database" do
    expect {
      described_class.ensure_schema_target!("postgres://postgres@127.0.0.1:5432/ebwiki_hanami_test")
    }.not_to raise_error
  end

  it "refuses a hosted database without repeating the password" do
    url = "postgres://postgres:super-secret@db.example.com:5432/ebwiki_production"

    expect { described_class.ensure_local!(url) }.to raise_error(described_class::RemoteDatabaseError) { |error|
      expect(error.message).to include("db.example.com")
      expect(error.message).not_to include("super-secret")
    }
  end

  it "refuses to change the Rails development database on localhost" do
    url = "postgres://postgres@127.0.0.1:5432/ebwiki_development"

    expect { described_class.ensure_schema_target!(url) }.to raise_error(described_class::RemoteDatabaseError) { |error|
      expect(error.message).to include("ebwiki_development")
    }
  end

  it "refuses a database URL it cannot read" do
    expect { described_class.ensure_local!("not a url") }.to raise_error(described_class::RemoteDatabaseError, /could not be read/)
  end
end
