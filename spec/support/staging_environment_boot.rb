# frozen_string_literal: true

# Environment for specs that boot a separate Rails process with RAILS_ENV=staging
# (see StagingAssetHostHelper).
module StagingEnvironmentBoot
  module_function

  def staging_boot_env(redis_url)
    {
      'RAILS_ENV' => 'staging',
      'REDIS_URL' => redis_url,
      'SECRET_KEY_BASE' => 'ci_staging_cache_boot_only',
      'PT_SILENCE_AR_COMPAT_WARNING' => 'true',
      'NEW_RELIC_LICENSE_KEY' => 'ci_staging_cache_boot',
      'DISABLE_SPRING' => '1'
    }
  end
end
