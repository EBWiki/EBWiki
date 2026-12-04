# frozen_string_literal: true

require 'open3'
require 'tmpdir'
require 'fileutils'

# Runs the deploy scripts with PATH stubs (no real Rails, database or R2).
#
# run_release_tasks: release-tasks.sh with a `bundle` stub that records each
# rails task and exits with `task_exit`.
#
# run_backup_gate: scripts/release-backup-gate.sh with a `curl` stub that serves
# `receipt_json` as the downloaded receipt, or fails like a 404 when it is nil.
module ReleaseTasksScriptHelper
  module_function

  def run_release_tasks(rails_env:, task_exit: 0)
    Dir.mktmpdir do |tmpdir|
      bin_dir = install_stub(tmpdir, 'bundle', stub_bundle_body)
      log_path = File.join(tmpdir, 'invocations.log')
      result = run_script('release-tasks.sh', stub_env(bin_dir).merge(
                                                'RAILS_ENV' => rails_env,
                                                'RELEASE_TASKS_STUB_LOG' => log_path,
                                                'RELEASE_TASKS_STUB_EXIT' => task_exit.to_s
                                              ))
      result.merge(invocations: File.exist?(log_path) ? File.read(log_path).lines.map(&:chomp) : [])
    end
  end

  def run_backup_gate(env:, receipt_json: nil)
    Dir.mktmpdir do |tmpdir|
      bin_dir = install_stub(tmpdir, 'curl', stub_curl_body)
      receipt_path = File.join(tmpdir, 'receipt.json')
      File.write(receipt_path, receipt_json) if receipt_json
      run_script('scripts/release-backup-gate.sh', stub_env(bin_dir).merge(env).merge(
                                                     'RELEASE_TASKS_STUB_RECEIPT' => receipt_json ? receipt_path : ''
                                                   ))
    end
  end

  def install_stub(tmpdir, name, body)
    bin_dir = File.join(tmpdir, 'bin')
    FileUtils.mkdir_p(bin_dir)
    path = File.join(bin_dir, name)
    File.write(path, body)
    File.chmod(0o755, path)
    bin_dir
  end

  def stub_env(bin_dir)
    ENV.to_h.merge(
      'PATH' => [bin_dir, ENV.fetch('PATH', '/usr/bin:/bin')].join(File::PATH_SEPARATOR)
    )
  end

  def run_script(path, child_env)
    stdout, stderr, status = Open3.capture3(child_env, 'bash', Rails.root.join(path).to_s,
                                            chdir: Rails.root.to_s)
    { exitstatus: status.exitstatus, success?: status.success?, stdout: stdout, stderr: stderr }
  end

  def stub_bundle_body
    <<~BASH
      #!/usr/bin/env bash
      if [[ "${1:-}" == "exec" && "${2:-}" == "rails" ]]; then
        echo "rails ${3:-}" >>"${RELEASE_TASKS_STUB_LOG:?}"
        exit "${RELEASE_TASKS_STUB_EXIT:-0}"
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
  private_class_method :install_stub, :stub_env, :run_script, :stub_bundle_body, :stub_curl_body
end

RSpec.configure do |config|
  config.include ReleaseTasksScriptHelper
end
