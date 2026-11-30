# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CaseSearch do
  let(:texas) { FactoryBot.create(:state_texas) }
  let(:louisiana) { FactoryBot.create(:state_louisiana) }
  let!(:houston_case) do
    FactoryBot.create(
      :case,
      title: 'Police shooting in Houston',
      blurb: 'Officer-involved shooting downtown',
      overview: 'A detailed overview of the Houston incident',
      city: 'Houston',
      state: texas,
      date: 1.week.ago,
      summary: 'initial entry'
    )
  end
  let!(:baton_rouge_case) do
    FactoryBot.create(
      :case,
      title: 'Vehicular incident in Baton Rouge',
      blurb: 'Traffic stop escalation',
      overview: 'Different unrelated content',
      city: 'Baton Rouge',
      state: louisiana,
      date: 1.day.ago,
      summary: 'initial entry'
    )
  end
  let!(:older_shooting_case) do
    FactoryBot.create(
      :case,
      title: 'Archive shooting in Houston suburbs',
      blurb: 'Historical shooting records',
      overview: 'Older Houston-area shooting',
      city: 'Houston',
      state: texas,
      date: 3.months.ago,
      summary: 'archived entry'
    )
  end

  it 'matches cases by full-text query (exact)' do
    results = described_class.new(query: 'shooting').call
    expect(results).to include(houston_case)
    expect(results).not_to include(baton_rouge_case)
  end

  it 'supports prefix matching via tsearch' do
    results = described_class.new(query: 'shoot').call
    expect(results).to include(houston_case)
  end

  it 'tolerates a title misspelling via title trigram' do
    results = described_class.new(query: 'Housten').call
    expect(results).to include(houston_case)
  end

  it 'returns no rows for nonsense queries' do
    results = described_class.new(query: 'nonexistent_term_xyz').call
    expect(results).to be_empty
  end

  it 'filters by state_id' do
    results = described_class.new(query: nil, options: { state_id: louisiana.id }).call
    expect(results).to include(baton_rouge_case)
    expect(results).not_to include(houston_case)
  end

  it 'treats a * query as match-all' do
    results = described_class.new(query: '*').call
    expect(results).to include(houston_case, baton_rouge_case)
  end

  it 'treats a nil query as match-all' do
    results = described_class.new(query: nil).call
    expect(results).to include(houston_case, baton_rouge_case, older_shooting_case)
  end

  it 'treats a whitespace-only query as match-all' do
    results = described_class.new(query: "  \t  ").call
    expect(results).to include(houston_case, baton_rouge_case, older_shooting_case)
  end

  it 'paginates with Kaminari' do
    results = described_class.new(query: nil).call
    expect(results.current_page).to eq(1)
    expect(results.limit_value).to eq(described_class::PER_PAGE)
    expect(results.total_count).to eq(3)
  end

  it 'orders blank-query results by date descending' do
    results = described_class.new(query: nil).call
    expect(results.to_a).to eq([baton_rouge_case, houston_case, older_shooting_case])
  end

  it 'orders nonblank search results by pg_search rank, then date and id' do
    title_match = FactoryBot.create(
      :case,
      title: 'Alphawolf custody case',
      blurb: 'Short blurb',
      overview: 'Unrelated overview text',
      city: 'Houston',
      state: texas,
      date: 6.months.ago,
      summary: 'title match summary'
    )
    body_only = FactoryBot.create(
      :case,
      title: 'Traffic stop incident',
      blurb: 'No special term in the blurb field',
      overview: 'Witnesses described an Alphawolf detail in the report',
      city: 'Baton Rouge',
      state: louisiana,
      date: 1.day.ago,
      summary: 'body match summary'
    )

    results = described_class.new(query: 'Alphawolf').call.to_a
    expect(results.first).to eq(title_match)
    expect(results).to include(body_only)
    expect(results.index(title_match)).to be < results.index(body_only)
  end

  it 'uses GIN indexes on tsv and title for combined search queries' do
    bulk_state = FactoryBot.create(:state_texas)
    800.times do |index|
      FactoryBot.create(
        :case,
        title: "Unrelated case #{index}",
        blurb: 'background text without search keywords',
        city: 'Dallas',
        state: bulk_state
      )
    end

    inner_sql = Case.search_text('shooting').to_sql[/INNER JOIN \((.+)\) pg_search_/m, 1]
    filter_sql = inner_sql.sub(
      /\ASELECT .+? FROM "cases" WHERE /m,
      'SELECT "cases"."id" FROM "cases" WHERE '
    )
    tsv_only_sql = filter_sql.sub(/ OR .+\z/, '')
    title_only_sql = %(SELECT "cases"."id" FROM "cases" WHERE 'shooting' <% ("cases"."title")::text)

    Case.connection.execute('ANALYZE cases')

    tsv_plan = Case.connection.transaction do
      Case.connection.execute('SET LOCAL enable_seqscan = off')
      Case.connection.select_values("EXPLAIN #{tsv_only_sql}")
    end.join("\n")

    title_plan = Case.connection.transaction do
      Case.connection.execute('SET LOCAL enable_seqscan = off')
      Case.connection.select_values("EXPLAIN #{title_only_sql}")
    end.join("\n")

    indexable_filter_sql = filter_sql.gsub(
      'coalesce(cast("cases"."title" AS text), \'\')',
      'cast("cases"."title" AS text)'
    )

    plan = Case.connection.transaction do
      Case.connection.execute('SET LOCAL enable_seqscan = off')
      Case.connection.execute('SET LOCAL random_page_cost = 1')
      Case.connection.select_values("EXPLAIN #{indexable_filter_sql}")
    end.join("\n")

    combined_sql = Case.search_text('shooting').to_sql
    expect(combined_sql).to include('tsv')
    expect(combined_sql).not_to match(/\b(blurb|overview|summary)\b/)
    expect(combined_sql).to include('<%')

    expect(tsv_plan).to match(/index_cases_on_tsv/i)
    expect(tsv_plan).not_to match(/Seq Scan on cases\b/i)
    expect(title_plan).to match(/index_cases_on_title_trgm/i)
    expect(title_plan).not_to match(/Seq Scan on cases\b/i)

    expect(plan).to match(/index_cases_on_tsv/i)
    expect(plan).to match(/index_cases_on_title_trgm/i)
    expect(plan).to match(/BitmapOr/i)
    expect(plan).not_to match(/Seq Scan on cases\b/i)
  end
end
