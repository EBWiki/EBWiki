# frozen_string_literal: true

RSpec.describe EbWiki::DataGuard do
  def guard(env)
    described_class.new(env: {"DATABASE_URL" => "postgres://u:p@db.internal:5432/ebwiki_hanami"}.merge(env))
  end

  describe "#database_name" do
    it "reads the database name from DATABASE_URL" do
      expect(guard({}).database_name).to eq("ebwiki_hanami")
    end

    it "refuses when DATABASE_URL names no database" do
      expect { guard("DATABASE_URL" => "postgres://db.internal").database_name }
        .to raise_error(described_class::Refusal, /no database name/)
    end
  end

  describe "#confirm_restore!" do
    it "refuses without RESTORE_DUMP=1" do
      expect { guard("CONFIRM_RESTORE_DATABASE" => "ebwiki_hanami").confirm_restore! }
        .to raise_error(described_class::Refusal, /RESTORE_DUMP=1/)
    end

    it "refuses when RESTORE_DUMP=1 is left set without a confirmation" do
      expect { guard("RESTORE_DUMP" => "1").confirm_restore! }
        .to raise_error(described_class::Refusal, /CONFIRM_RESTORE_DATABASE=ebwiki_hanami/)
    end

    it "refuses when the confirmation names a different database" do
      expect { guard("RESTORE_DUMP" => "1", "CONFIRM_RESTORE_DATABASE" => "railway").confirm_restore! }
        .to raise_error(described_class::Refusal, /CONFIRM_RESTORE_DATABASE/)
    end

    it "allows a restore when the confirmation names the target database" do
      expect { guard("RESTORE_DUMP" => "1", "CONFIRM_RESTORE_DATABASE" => "ebwiki_hanami").confirm_restore! }
        .not_to raise_error
    end

    it "needs the confirmation even in the test environment" do
      expect { guard("RESTORE_DUMP" => "1", "HANAMI_ENV" => "test").confirm_restore! }
        .to raise_error(described_class::Refusal)
    end
  end

  describe "#confirm_seed!" do
    it "allows seeding in development, test and CI" do
      expect { guard("HANAMI_ENV" => "development").confirm_seed! }.not_to raise_error
      expect { guard("HANAMI_ENV" => "test").confirm_seed! }.not_to raise_error
      expect { guard("HANAMI_ENV" => "production", "CI" => "true").confirm_seed! }.not_to raise_error
    end

    it "refuses to seed a deployed database without a confirmation" do
      expect { guard("HANAMI_ENV" => "production").confirm_seed! }
        .to raise_error(described_class::Refusal, /CONFIRM_SEED_DATABASE=ebwiki_hanami/)
    end

    it "allows seeding a deployed database the confirmation names" do
      expect { guard("HANAMI_ENV" => "production", "CONFIRM_SEED_DATABASE" => "ebwiki_hanami").confirm_seed! }
        .not_to raise_error
    end
  end

  describe "#seed_password" do
    it "uses STAGING_SEED_PASSWORD when set" do
      expect(guard("HANAMI_ENV" => "production", "STAGING_SEED_PASSWORD" => "s3cret").seed_password).to eq("s3cret")
    end

    it "keeps the fixed password only for local and CI databases" do
      expect(guard("HANAMI_ENV" => "test").seed_password).to eq("password123")
    end

    it "refuses to seed a deployed database with no password set" do
      expect { guard("HANAMI_ENV" => "production", "STAGING_SEED_PASSWORD" => "").seed_password }
        .to raise_error(described_class::Refusal, /STAGING_SEED_PASSWORD/)
    end
  end
end
