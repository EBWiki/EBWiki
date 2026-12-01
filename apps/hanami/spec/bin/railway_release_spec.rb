# frozen_string_literal: true

require "open3"
require "tmpdir"

# Runs bin/railway-release with a fake `bundle` on PATH that records each call,
# so the script's order and gates are tested without a database.
RSpec.describe "bin/railway-release" do
  def run_release(env)
    Dir.mktmpdir do |dir|
      log = File.join(dir, "calls.log")
      fake = File.join(dir, "bundle")
      File.write(fake, "#!/usr/bin/env bash\necho \"$*\" >> #{log}\n")
      File.chmod(0o755, fake)

      script = Hanami.app.root.join("bin/railway-release").to_s
      clean = {"RESTORE_DUMP" => nil, "CONFIRM_SEED_DATABASE" => nil, "CONFIRM_RESTORE_DATABASE" => nil}
      output, status = Open3.capture2e(clean.merge("PATH" => "#{dir}:#{ENV.fetch("PATH")}").merge(env), "bash", script)
      calls = File.exist?(log) ? File.readlines(log, chomp: true) : []
      [calls, output, status]
    end
  end

  it "migrates the schema but skips the demo seed on a normal deploy" do
    calls, output, status = run_release({})

    expect(status).to be_success
    expect(calls).to eq(["exec rake db:load_schema_if_needed", "exec rake db:adapt_prod_dump"])
    expect(output).to include("Skipping demo seed")
  end

  it "seeds only when CONFIRM_SEED_DATABASE is set" do
    calls, _output, status = run_release("CONFIRM_SEED_DATABASE" => "ebwiki_hanami")

    expect(status).to be_success
    expect(calls.last).to eq("exec hanami db seed")
  end

  it "hands a requested restore to db:restore_dump, which checks the confirmation" do
    calls, _output, status = run_release("RESTORE_DUMP" => "1")

    expect(status).to be_success
    expect(calls.first).to eq("exec rake db:restore_dump")
  end
end
