# frozen_string_literal: true

require_relative 'case_avatar_backfill/copier'
require_relative 'case_avatar_backfill/fog_target'
require_relative 'case_avatar_backfill/legacy_source'
require_relative 'case_avatar_backfill/report'

module EBWiki
  # Copies case portrait objects from the legacy blackopswiki bucket into the target store.
  class CaseAvatarBackfill
    class RegenerationError < StandardError; end

    include Copier

    def initialize(options = {})
      @source = options.fetch(:source) { LegacySource.new }
      @target = options[:target]
      @dry_run = options.fetch(:dry_run, true)
      @fix_db = options.fetch(:fix_db, false)
      @regenerator = options[:regenerator]
      @scope = options.fetch(:scope) { Case.all }
    end

    def call
      results = []
      each_case { |this_case| results << process_case(this_case) }
      Report.new(results: results, dry_run: @dry_run, fix_db: @fix_db)
    end

    private

    attr_reader :source, :target, :dry_run, :fix_db, :regenerator, :scope

    def each_case(&)
      scope.respond_to?(:find_each) ? scope.find_each(&) : scope.each(&)
    end

    def process_case(this_case)
      skip = skip_reason(this_case)
      return skipped_for(this_case, skip) if skip

      backfill_case(this_case)
    rescue SourceError, TargetError, RegenerationError => e
      error_result(this_case, e.message)
    end

    def error_result(this_case, message)
      Result.errored(
        case_id: this_case.id,
        avatar_column: this_case.read_attribute(:avatar),
        message: message
      )
    end

    def skipped_for(this_case, skipped_reason)
      Result.skipped(
        case_id: this_case.id,
        avatar_column: this_case.read_attribute(:avatar),
        skipped_reason:
      )
    end

    def backfill_case(this_case)
      raw, corrected, malformed = avatar_fields(this_case)
      apply_avatar_filename_fix(this_case, corrected) if malformed && fix_db && !dry_run

      copied, missing, errors = copy_version_objects(case_id: this_case.id, filename: corrected)
      regenerated, regen_errors = maybe_regenerate(case_id: this_case.id, filename: corrected,
                                                   copied:, missing:)
      errors.concat(regen_errors)
      build_success_result(
        case_id: this_case.id, avatar_column: raw, corrected_filename: corrected, malformed:,
        copied_keys: copied, missing_keys: missing, regenerated_keys: regenerated, errors: errors
      )
    end

    def build_success_result(attrs)
      Result.new(
        skipped_reason: nil,
        db_fix_proposed: attrs[:malformed] && (fix_db || dry_run),
        **attrs
      )
    end

    def avatar_fields(this_case)
      raw = this_case.read_attribute(:avatar).to_s
      [raw, CaseAvatarPath.corrected_filename(raw), CaseAvatarPath.malformed?(raw)]
    end

    def apply_avatar_filename_fix(this_case, corrected)
      # rubocop:disable-next Rails/SkipsModelValidations -- operator flag; fixes malformed CarrierWave filenames only
      this_case.update_column(:avatar, corrected)
    end

    def maybe_regenerate(case_id:, filename:, copied:, missing:)
      return [[], []] unless regeneration_allowed?(case_id, filename, copied)

      [apply_regeneration(case_id:, filename:, missing:), []]
    rescue SourceError, TargetError, RegenerationError => e
      [[], ["regenerate: #{e.message}"]]
    end

    def regeneration_allowed?(case_id, filename, copied)
      return false if dry_run || !target || !regenerator

      copied.include?(CaseAvatarPath.object_key(case_id, filename))
    end

    def apply_regeneration(case_id:, filename:, missing:)
      created = regenerator.regenerate_missing_versions(
        case_id:, filename:, source:, target:, missing_keys: missing
      )
      missing.reject! { |key| created.include?(key) }
      created
    end

    def skip_reason(this_case)
      return 'no_avatar_column' if this_case.read_attribute(:avatar).blank?
      return 'photo_removed' if this_case.photo_removed?
      return 'photo_hidden' if this_case.photo_hidden?

      nil
    end
  end
end
