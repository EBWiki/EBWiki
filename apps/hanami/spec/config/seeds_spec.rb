# frozen_string_literal: true

# The seed file must stop before writing anything when it runs against a
# deployed database that nobody confirmed.
RSpec.describe "config/db/seeds.rb", :db do
  def users
    Hanami.app["relations.users"]
  end

  around do |example|
    keys = %w[HANAMI_ENV CI CONFIRM_SEED_DATABASE STAGING_SEED_PASSWORD]
    previous = ENV.to_h.slice(*keys)
    example.run
  ensure
    keys.each { |key| ENV.delete(key) }
    ENV.update(previous)
  end

  it "refuses to seed a deployed database without CONFIRM_SEED_DATABASE, and adds no user" do
    ENV["HANAMI_ENV"] = "production"
    ENV.delete("CI")
    ENV.delete("CONFIRM_SEED_DATABASE")
    ENV["STAGING_SEED_PASSWORD"] = "not-used"

    expect { load Hanami.app.root.join("config/db/seeds.rb").to_s }
      .to raise_error(SystemExit, /CONFIRM_SEED_DATABASE=/)
    expect(users.where(email: "admin@example.com").count).to eq(0)
  end

  it "refuses to seed a confirmed deployed database with no password set" do
    ENV["HANAMI_ENV"] = "production"
    ENV.delete("CI")
    ENV["CONFIRM_SEED_DATABASE"] = EbWiki::DataGuard.new.database_name
    ENV.delete("STAGING_SEED_PASSWORD")

    expect { load Hanami.app.root.join("config/db/seeds.rb").to_s }
      .to raise_error(SystemExit, /STAGING_SEED_PASSWORD/)
    expect(users.where(email: "admin@example.com").count).to eq(0)
  end
end
