# frozen_string_literal: true

class StagingUserScrub
  # The account name, the profile link built from it, and the profile fields on
  # users. Names and links become per-user placeholders; the rest is cleared.
  module Profile
    NAME = "'Member ' || id"
    SLUG = "'member-' || id"
    COLUMNS = %i[storytime_name description state_id state city latitude longitude
                 facebook_url twitter_url linkedin].freeze
    ASSIGNMENTS = ["name = #{NAME}", "slug = #{SLUG}",
                   *COLUMNS.map { |column| "#{column} = NULL" }].join(', ').freeze
    # Names and profile links held in other tables. The row id keeps each
    # earlier link unique.
    TABLES = [
      TableScrub.new(table: 'friendly_id_slugs', label: 'earlier profile links',
                     only: { sluggable_type: 'User' },
                     values: { slug: Arel.sql("'member-' || sluggable_id || '-' || id") }),
      TableScrub.new(table: 'rollout_histories', label: 'rollout author names',
                     values: { author_name: 'Member' })
    ].freeze

    module_function

    def names_left(users)
      users.where("name IS DISTINCT FROM #{NAME}").count
    end

    def slugs_left(users)
      users.where("slug IS DISTINCT FROM #{SLUG}").count
    end

    def filled_in(users)
      COLUMNS.map { |column| users.where.not(column => nil) }.reduce(:or).count
    end
  end
end
