# frozen_string_literal: true

require "rake"

RSpec.describe "db dump restore tasks", :db do
  def db
    Hanami.app["db.rom"].gateways[:default].connection
  end

  def invoke(task_name)
    Rake::Task[task_name].reenable
    Rake::Task[task_name].invoke
  end

  before(:all) do
    Rake.application.rake_require("tasks/schema", [Hanami.app.root.join("lib").to_s])
    Rake::Task.define_task(:environment)
  end

  it "refuses to restore without RESTORE_DUMP=1" do
    previous = ENV.delete("RESTORE_DUMP")
    expect { invoke("db:restore_dump") }.to raise_error(SystemExit, /RESTORE_DUMP=1/)
  ensure
    ENV["RESTORE_DUMP"] = previous if previous
  end

  it "refuses to restore when RESTORE_DUMP=1 is left set without CONFIRM_RESTORE_DATABASE" do
    previous = ENV.to_h.slice("RESTORE_DUMP", "CONFIRM_RESTORE_DATABASE")
    ENV["RESTORE_DUMP"] = "1"
    ENV.delete("CONFIRM_RESTORE_DATABASE")
    cases_before = db[:cases].count

    expect { invoke("db:restore_dump") }.to raise_error(SystemExit, /CONFIRM_RESTORE_DATABASE=/)
    expect(db[:cases].count).to eq(cases_before)
  ensure
    %w[RESTORE_DUMP CONFIRM_RESTORE_DATABASE].each { |key| ENV.delete(key) }
    ENV.update(previous)
  end

  it "refuses to restore when the confirmation names another database" do
    previous = ENV.to_h.slice("RESTORE_DUMP", "CONFIRM_RESTORE_DATABASE")
    ENV["RESTORE_DUMP"] = "1"
    ENV["CONFIRM_RESTORE_DATABASE"] = "some_other_database"

    expect { invoke("db:restore_dump") }.to raise_error(SystemExit, /CONFIRM_RESTORE_DATABASE=/)
  ensure
    %w[RESTORE_DUMP CONFIRM_RESTORE_DATABASE].each { |key| ENV.delete(key) }
    ENV.update(previous)
  end

  it "renames cause_of_death_name and adds tsv" do
    db.run("ALTER TABLE cases DROP COLUMN IF EXISTS tsv")
    db.run("ALTER TABLE cases RENAME COLUMN cause_of_death TO cause_of_death_name")
    db.run(File.read(Hanami.app.root.join("config/db/dump_compat.sql")))

    columns = db[:cases].columns
    expect(columns).to include(:cause_of_death)
    expect(columns).not_to include(:cause_of_death_name)
    expect(columns).to include(:tsv)
  end

  it "creates sessions when the dump omitted the table" do
    db.run("DROP TABLE IF EXISTS sessions")
    db.run(File.read(Hanami.app.root.join("config/db/dump_compat.sql")))
    expect(db.table_exists?(:sessions)).to be(true)
  end
end
