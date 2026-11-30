# frozen_string_literal: true

require 'open3'
require 'tmpdir'
require 'fileutils'

# Runs release-tasks.sh with a PATH stub for `bundle` that records invocations
# and exits with configured statuses (no real Rails or database).
module ReleaseTasksScriptHelper
  module_function

  def run_release_tasks(rails_env:, migrate_exit: 0, sample_exit: 0)
    Dir.mktmpdir { |tmpdir| run_release_tasks_in(tmpdir, rails_env, migrate_exit, sample_exit) }
  end

  def run_release_tasks_in(tmpdir, rails_env, migrate_exit, sample_exit)
    bin_dir = install_bundle_stub(tmpdir)
    log_path = File.join(tmpdir, 'invocations.log')
    child_env = stub_child_env(
      rails_env: rails_env,
      migrate_exit: migrate_exit,
      sample_exit: sample_exit,
      log_path: log_path,
      bin_dir: bin_dir
    )
    run_release_tasks_script(child_env, log_path)
  end

  def install_bundle_stub(tmpdir)
    bin_dir = File.join(tmpdir, 'bin')
    FileUtils.mkdir_p(bin_dir)
    bundle_path = File.join(bin_dir, 'bundle')
    File.write(bundle_path, stub_bundle_body)
    File.chmod(0o755, bundle_path)
    bin_dir
  end

  def stub_child_env(rails_env:, migrate_exit:, sample_exit:, log_path:, bin_dir:)
    ENV.to_h.merge(
      'RAILS_ENV' => rails_env,
      'RELEASE_TASKS_STUB_LOG' => log_path,
      'RELEASE_TASKS_STUB_MIGRATE_EXIT' => migrate_exit.to_s,
      'RELEASE_TASKS_STUB_SAMPLE_EXIT' => sample_exit.to_s,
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
          db:migrate) exit "${RELEASE_TASKS_STUB_MIGRATE_EXIT:-0}" ;;
          staging:sample_content) exit "${RELEASE_TASKS_STUB_SAMPLE_EXIT:-0}" ;;
        esac
      fi
      echo "unexpected bundle invocation: $*" >&2
      exit 127
    BASH
  end
  private_class_method :run_release_tasks_in, :install_bundle_stub, :stub_child_env,
                       :run_release_tasks_script, :build_result, :stub_bundle_body
end

RSpec.configure do |config|
  config.include ReleaseTasksScriptHelper
end
