# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/pg_search_migration_support')

RSpec.describe PgSearchMigrationSupport do
  describe '.cases_tsv_shape' do
    it 'reads the weighted generated column installed by db/structure.sql' do
      expect(described_class.cases_tsv_shape(ActiveRecord::Base.connection)).to eq(:weighted)
    end
  end

  describe '.owned_title_trgm_index?' do
    it 'accepts allowlisted plain and coalesced title indexes' do
      plain_def = 'CREATE INDEX index_cases_on_title_trgm ON public.cases USING gin (title gin_trgm_ops)'
      coalesced_def = "CREATE INDEX ... ON public.cases USING gin (coalesce((title)::text, ''::text) gin_trgm_ops)"
      expect(described_class.owned_title_trgm_index?('index_cases_on_title_trgm', plain_def)).to be(true)
      expect(described_class.owned_title_trgm_index?(
               'index_cases_on_title_trgm_coalesced', coalesced_def
             )).to be(true)
    end

    it 'rejects allowlisted names whose expression is not a title trigram index' do
      fake = 'CREATE INDEX index_cases_on_title_trgm ON public.cases ' \
             "USING gin (coalesce(city::text, 'title'::text) gin_trgm_ops)"
      expect(described_class.owned_title_trgm_index?('index_cases_on_title_trgm',
                                                     fake)).to be(false)
    end
  end
end
