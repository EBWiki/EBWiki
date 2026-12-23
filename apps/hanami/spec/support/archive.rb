# frozen_string_literal: true

module ArchiveFixture
  def connection
    Hanami.app["db.gateway"].connection
  end

  def reset_archive!
    connection.run(<<~SQL)
      TRUNCATE comments, links, case_agencies, subjects, agencies, cases, users, states
      RESTART IDENTITY CASCADE
    SQL
  end

  def insert_state(name: "South Carolina", ansi_code: "SC")
    now = Time.now.utc
    connection[:states].insert(
      name: name,
      iso: ansi_code,
      ansi_code: ansi_code,
      slug: ansi_code.downcase,
      created_at: now,
      updated_at: now
    )
  end

  def insert_user(name:, email:)
    now = Time.now.utc
    connection[:users].insert(
      name: name,
      email: email,
      encrypted_password: "not-a-password",
      created_at: now,
      updated_at: now
    )
  end

  def insert_case(attrs = {})
    now = Time.now.utc
    connection[:cases].insert({
      title: "Example case",
      city: "Charleston",
      overview: "An overview of the case.",
      summary: "A short summary.",
      slug: "example-case",
      created_at: now,
      updated_at: now
    }.merge(attrs))
  end
end

RSpec.configure do |config|
  config.include ArchiveFixture, type: :request

  config.before(:each, type: :request) do
    reset_archive!
  end
end
