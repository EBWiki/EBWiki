# frozen_string_literal: true

require 'tmpdir'

module Ebwiki
  module PreCommit
    class BrakemanRunner
      def initialize(repo_root:, git: GitCommand.new(repo_root: repo_root))
        @repo_root = repo_root
        @git = git
      end

      def run_full_repo!(logger: ->(*) {})
        baseline = validated_baseline(@repo_root)
        with_brakeman(@repo_root) do |tracker|
          finish_scan!(tracker, logger, 'repository tree', baseline)
        end
      end

      def run(staged:, logger: ->(*) {}) # rubocop:disable Metrics/MethodLength
        if staged.skip_reason_for('Brakeman')
          return logger.call(:info,
                             staged.skip_reason_for('Brakeman')) || :skipped
        end
        unless staged.brakeman_needed?
          return logger.call(:info,
                             'No security-relevant paths staged; skipping Brakeman.') || :skipped
        end

        Snapshot.new(repo_root: @repo_root, git: @git).with_staged_app do |app_root|
          baseline = validated_baseline(app_root)
          with_brakeman(app_root) do |tracker|
            finish_scan!(tracker, logger, 'staged app snapshot', baseline)
          end
        end
      end

      private

      def validated_baseline(scanned_root)
        baseline = BrakemanBaseline.new(repo_root: scanned_root)
        baseline.validate!
        baseline
      end

      def with_brakeman(app_root = @repo_root)
        require 'brakeman'
        verify_staged_version!(app_root)
        yield scan_app(app_root)
      rescue LoadError => e
        raise ToolMissingError.new(
          'Brakeman is not available. Run `bundle install` in the repo root.',
          instructions: e.message
        )
      end

      # A staged lockfile can request a different scanner from the one loaded by Bundler.
      def verify_staged_version!(app_root)
        lockfile = verified_lockfile(app_root)
        return unless lockfile

        require 'bundler'
        specs = Bundler::LockfileParser.new(File.read(lockfile)).specs
        locked = specs.find { |spec| spec.name == 'brakeman' }
        return if locked && Gem.loaded_specs['brakeman']&.version == locked.version

        raise ToolFailedError,
              'Brakeman version differs from the staged lockfile. Run bundle install and retry.'
      end

      def verified_lockfile(app_root)
        lockfile = File.join(app_root, 'Gemfile.lock')
        if File.symlink?(lockfile)
          raise ToolFailedError, 'Gemfile.lock must not be a symbolic link.'
        end
        return lockfile if File.file?(lockfile)
        return unless File.exist?(File.join(app_root, 'Gemfile'))

        raise ToolFailedError, 'Missing Gemfile.lock. Stage the lockfile and run bundle install.'
      end

      # Evaluate unfiltered warnings against the validated baseline and ignore file from
      # scanned_root so an alternate ignore_file in config/brakeman.yml cannot bypass the gate.
      def finish_scan!(tracker, logger, label, baseline)
        ensure_scanner_clean!(tracker, logger)
        baseline.reject_unapproved!(tracker.warnings, logger: logger)
        logger.call(:info, "Brakeman passed for #{label}.")
        :passed
      end

      def scan_app(app_root) # rubocop:disable Metrics/MethodLength
        Dir.mktmpdir('ebwiki-brakeman-') do |scratch|
          Brakeman.run(
            app_path: app_root,
            config_file: config_file_for(app_root, scratch),
            ignore_file: File.join(app_root, BrakemanBaseline::IGNORE_PATH),
            print_report: false,
            min_confidence: 2,
            exit_on_warn: false, exit_on_error: false,
            run_all_checks: true,
            # A staged config/brakeman.yml must not write report or ignore files for the developer.
            output_files: nil, interactive_ignore: false,
            quiet: true
          )
        end
      end

      # Without an explicit file Brakeman falls back to ~/.brakeman/config.yml and
      # /etc/brakeman/config.yml, so one person's settings could skip checks.
      def config_file_for(app_root, scratch)
        dir = File.join(app_root, 'config')
        tracked = File.join(dir, 'brakeman.yml')
        if File.symlink?(dir) || File.symlink?(tracked) ||
           (File.exist?(tracked) && !File.file?(tracked))
          raise ToolFailedError,
                'Brakeman configuration must be a regular file inside the staged repository.'
        end
        return tracked if File.file?(tracked)

        File.join(scratch, 'brakeman.yml').tap { |empty| File.write(empty, "--- {}\n") }
      end

      def ensure_scanner_clean!(tracker, logger)
        errors = tracker.instance_variable_get(:@errors) || []
        return if errors.empty?

        message = errors.map { |error| error[:error] || error['error'] || error.to_s }.join("\n")
        logger.call(:error, message)
        raise ToolFailedError.new('Brakeman encountered scanner errors.', instructions: message)
      end
    end
  end
end
