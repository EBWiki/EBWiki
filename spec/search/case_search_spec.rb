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

  it 'ranks an exact title token above a weaker fuzzy title match' do
    will_exact = FactoryBot.create(
      :case,
      title: 'Will Smith custody update',
      blurb: 'Background',
      overview: 'Overview',
      city: 'Houston',
      state: texas,
      date: 3.months.ago,
      summary: 'summary'
    )
    will_fuzzy = FactoryBot.create(
      :case,
      title: 'Williamsville traffic stop',
      blurb: 'Background',
      overview: 'Overview',
      city: 'Dallas',
      state: texas,
      date: 1.day.ago,
      summary: 'summary'
    )

    results = described_class.new(query: 'Will').call.to_a
    expect(results).to include(will_exact, will_fuzzy)
    expect(results.first).to eq(will_exact)
  end

  it 'ranks an exact personal name above a fuzzier title match' do
    william_exact = FactoryBot.create(
      :case,
      title: 'William Henderson case',
      blurb: 'Background',
      overview: 'Overview',
      city: 'Houston',
      state: texas,
      date: 4.months.ago,
      summary: 'summary'
    )
    william_fuzzy = FactoryBot.create(
      :case,
      title: 'Williamsville area incident',
      blurb: 'Background',
      overview: 'Overview',
      city: 'Dallas',
      state: texas,
      date: 1.day.ago,
      summary: 'summary'
    )

    results = described_class.new(query: 'William').call.to_a
    expect(results).to include(william_exact, william_fuzzy)
    expect(results.first).to eq(william_exact)
  end

  it 'orders nonblank search results by combined rank, then date and id' do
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

  it 'uses GIN indexes for pg_search subqueries without seq scans' do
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

    Case.connection.execute('ANALYZE cases')

    %w[shooting Housten].each do |query|
      search_sql = Case.search_text(query).to_sql
      inner_sql = search_sql[/INNER JOIN \((.+)\) pg_search_/m, 1]

      plan = Case.connection.transaction do
        Case.connection.execute('SET LOCAL enable_seqscan = off')
        Case.connection.select_values("EXPLAIN #{inner_sql}")
      end.join("\n")

      expect(search_sql).to include('tsv')
      expect(search_sql).not_to match(/\b(blurb|overview|summary)\b/)
      expect(inner_sql).to include('coalesce(cast("cases"."title" AS text)')

      expect(plan).to match(/Bitmap Index Scan on index_cases_on_tsv/i)
      expect(plan).to match(/Bitmap Index Scan on index_cases_on_title_trgm/i)
      expect(plan).not_to match(/Seq Scan on cases\b/i)
    end
  end
end
