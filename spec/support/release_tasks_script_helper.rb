# frozen_string_literal: true

require 'open3'
require 'tmpdir'
require 'fileutils'

# Runs release-tasks.sh with PATH stubs (no real Rails, database or R2):
# - `bundle` records each rails task and exits with the configured status;
#   `rails db:abort_if_pending_migrations` fails when `pending: true`.
# - `curl` serves `receipt_json` as the downloaded backup receipt, or fails
#   like a 404 when it is nil.
# `gate_env` adds environment variables for scripts/release-backup-gate.sh.
module ReleaseTasksScriptHelper
  module_function

  STUB_DEFAULTS = { migrate_exit: 0, sample_exit: 0, pending: false, receipt_json: nil, gate_env: {} }.freeze

  def run_release_tasks(rails_env:, **stubs)
    stubs = STUB_DEFAULTS.merge(stubs)
    Dir.mktmpdir { |tmpdir| run_release_tasks_in(tmpdir, rails_env, stubs) }
  end

  def run_release_tasks_in(tmpdir, rails_env, stubs)
    bin_dir = install_stubs(tmpdir)
    log_path = File.join(tmpdir, 'invocations.log')
    receipt_path = File.join(tmpdir, 'receipt.json')
    File.write(receipt_path, stubs[:receipt_json]) if stubs[:receipt_json]
    child_env = stub_child_env(rails_env, stubs, log_path, bin_dir).merge(
      'RELEASE_TASKS_STUB_RECEIPT' => stubs[:receipt_json] ? receipt_path : ''
    )
    run_release_tasks_script(child_env, log_path)
  end

  def install_stubs(tmpdir)
    bin_dir = File.join(tmpdir, 'bin')
    FileUtils.mkdir_p(bin_dir)
    { 'bundle' => stub_bundle_body, 'curl' => stub_curl_body }.each do |name, body|
      path = File.join(bin_dir, name)
      File.write(path, body)
      File.chmod(0o755, path)
    end
    bin_dir
  end

  def stub_child_env(rails_env, stubs, log_path, bin_dir)
    ENV.to_h.merge(stubs[:gate_env]).merge(
      'RAILS_ENV' => rails_env,
      'RELEASE_TASKS_STUB_LOG' => log_path,
      'RELEASE_TASKS_STUB_MIGRATE_EXIT' => stubs[:migrate_exit].to_s,
      'RELEASE_TASKS_STUB_SAMPLE_EXIT' => stubs[:sample_exit].to_s,
      'RELEASE_TASKS_STUB_PENDING_EXIT' => stubs[:pending] ? '1' : '0',
      'PATH' => [bin_dir, ENV.fetch('PATH', '/usr/bin:/bin')].join(File::PATH_SEPARATOR)
    )
  end

  def run_release_tasks_script(child_env, log_path)
    stdout, stderr, status = Open3.capture3(
      child_env,
      'bash',
      Rails.root.join('release-tasks.sh').to_s,
      chdir: Rails.root.to_s
    )
    invocations = File.exist?(log_path) ? File.read(log_path).lines.map(&:chomp) : []
    build_result(status, stdout, stderr, invocations)
  end

  def build_result(status, stdout, stderr, invocations)
    {
      exitstatus: status.exitstatus,
      success?: status.success?,
      stdout: stdout,
      stderr: stderr,
      invocations: invocations
    }
  end

  def stub_bundle_body
    <<~BASH
      #!/usr/bin/env bash
      if [[ "${1:-}" == "exec" && "${2:-}" == "rails" ]]; then
        echo "rails ${3:-}" >>"${RELEASE_TASKS_STUB_LOG:?}"
        case "${3:-}" in
          db:abort_if_pending_migrations) exit "${RELEASE_TASKS_STUB_PENDING_EXIT:-0}" ;;
          db:migrate) exit "${RELEASE_TASKS_STUB_MIGRATE_EXIT:-0}" ;;
          staging:sample_content) exit "${RELEASE_TASKS_STUB_SAMPLE_EXIT:-0}" ;;
        esac
      fi
      echo "unexpected bundle invocation: $*" >&2
      exit 127
    BASH
  end

  def stub_curl_body
    <<~BASH
      #!/usr/bin/env bash
      cat >/dev/null
      out=""
      while [ $# -gt 0 ]; do
        [ "$1" = "--output" ] && out="$2"
        shift
      done
      [ -n "${RELEASE_TASKS_STUB_RECEIPT:-}" ] || { echo "curl: (22) 404 (stub)" >&2; exit 22; }
      cp "$RELEASE_TASKS_STUB_RECEIPT" "$out"
    BASH
  end
  private_class_method :run_release_tasks_in, :install_stubs, :stub_child_env,
                       :run_release_tasks_script, :build_result, :stub_bundle_body,
                       :stub_curl_body
end

RSpec.configure do |config|
  config.include ReleaseTasksScriptHelper
end
