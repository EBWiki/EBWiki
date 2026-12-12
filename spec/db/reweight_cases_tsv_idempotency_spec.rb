# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/pg_search_migration_support')
require Rails.root.join('db/migrate/20261130020000_reweight_cases_tsv_for_search.rb')
require Rails.root.join('db/migrate/20261130030000_add_coalesced_title_trgm_index_for_pg_search.rb')

module ReweightTsvSpecHelpers
  # DROP COLUMN plus ADD COLUMN gives tsv a new attnum, so an unchanged attnum
  # means the migration did not rewrite the column.
  def tsv_attnum
    ActiveRecord::Base.connection.select_value(<<~SQL.squish)
      SELECT attnum FROM pg_attribute
      WHERE attrelid = 'cases'::regclass AND attname = 'tsv' AND NOT attisdropped
    SQL
  end

  def tsv_shape
    PgSearchMigrationSupport.cases_tsv_shape(ActiveRecord::Base.connection)
  end

  def quietly(&)
    ActiveRecord::Migration.suppress_messages(&)
  end
end

RSpec.shared_context 'with the pg_search migrations restored afterwards' do
  include ReweightTsvSpecHelpers

  let(:migration) { ReweightCasesTsvForSearch.new }

  around do |example|
    example.run
  ensure
    quietly do
      migration.up
      AddCoalescedTitleTrgmIndexForPgSearch.new.up
    end
  end
end

RSpec.describe ReweightCasesTsvForSearch, '#up on an already weighted tsv column' do
  include_context 'with the pg_search migrations restored afterwards'

  it 'keeps the existing column instead of rewriting it' do
    expect(tsv_shape).to eq(:weighted)
    before = tsv_attnum

    quietly { migration.up }

    expect(tsv_attnum).to eq(before)
    expect(tsv_shape).to eq(:weighted)
  end

  it 'rewrites the column when it is unweighted' do
    quietly { migration.down }
    unweighted_attnum = tsv_attnum

    quietly { migration.up }

    expect(tsv_shape).to eq(:weighted)
    expect(tsv_attnum).not_to eq(unweighted_attnum)
  end
end

RSpec.describe ReweightCasesTsvForSearch, '#down run twice' do
  include_context 'with the pg_search migrations restored afterwards'

  it 'rewrites to the unweighted column once and leaves it alone the second time' do
    quietly { migration.down }
    expect(tsv_shape).to eq(:unweighted)
    after_first_down = tsv_attnum

    quietly { migration.down }

    expect(tsv_attnum).to eq(after_first_down)
  end
end

RSpec.describe ReweightCasesTsvForSearch, 'retry after a canceled tsv index build' do
  include_context 'with the pg_search migrations restored afterwards'

  # Leaves an invalid index named index_cases_on_tsv, the state a canceled or
  # failed CREATE INDEX CONCURRENTLY leaves behind. The build divides by zero on
  # the first row, so it fails partway like a real one would. The table owner
  # can run this; it needs no superuser catalog write.
  def invalidate_tsv_index!
    connection = ActiveRecord::Base.connection
    FactoryBot.create(:case)
    connection.execute('DROP INDEX CONCURRENTLY IF EXISTS public.index_cases_on_tsv')
    connection.execute(
      'CREATE INDEX CONCURRENTLY index_cases_on_tsv ON public.cases ((1 / (id - id)))'
    )
  rescue ActiveRecord::StatementInvalid => e
    raise unless e.cause.is_a?(PG::DivisionByZero)
  end

  def tsv_index_valid?
    PgSearchMigrationSupport.index_entry_on_cases_table(
      ActiveRecord::Base.connection, 'index_cases_on_tsv'
    )&.valid?
  end

  it 'rebuilds an invalid tsv index on up without rewriting the column' do
    before = tsv_attnum
    invalidate_tsv_index!
    expect(tsv_index_valid?).to be(false)

    quietly { migration.up }

    expect(tsv_index_valid?).to be(true)
    expect(tsv_attnum).to eq(before)
  end

  it 'rebuilds an invalid tsv index on a repeated down' do
    quietly { migration.down }
    after_first_down = tsv_attnum
    invalidate_tsv_index!
    expect(tsv_index_valid?).to be(false)

    quietly { migration.down }

    expect(tsv_index_valid?).to be(true)
    expect(tsv_attnum).to eq(after_first_down)
  end
end
