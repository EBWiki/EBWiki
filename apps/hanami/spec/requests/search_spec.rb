# frozen_string_literal: true

require "stringio"

RSpec.describe "Search", type: :request do
  before do
    insert_case(title: "Walter Scott", slug: "walter-scott", city: "North Charleston", overview: "Traffic stop")
    insert_case(title: "Other Person", slug: "other-person", city: "Portland", overview: "A different case")
  end

  it "finds a case by words in the record and ignores a query that tries to change SQL" do
    get "/search", query: "Walter"

    expect(last_response.status).to eq(200)
    expect(last_response.body).to include("Walter Scott")
    expect(last_response.body).not_to include("Other Person")

    get "/search", query: "'; DROP TABLE cases;--"

    expect(last_response.status).to eq(200)
    expect(connection[:cases].count).to eq(2)
  end

  it "asks for text when the search is blank" do
    get "/search"

    expect(last_response.body).to include("Enter a name, city, or keyword.")
  end

  it "does not write the search text to the log" do
    original = $stdout
    $stdout = StringIO.new
    get "/search", query: "WalterUniqueName"
    output = $stdout.string

    expect(output).to include('"path":"/search"')
    expect(output).not_to include("WalterUniqueName")
  ensure
    $stdout = original
  end

  it "hides the search text in the application logger" do
    io = StringIO.new
    logger = Dry.Logger("eb_wiki_spec", stream: io, filters: Hanami.app.config.logger.filters)
    logger.info(query: "WalterUniqueName", db: "postgres")
    logger.info(params: {query: "WalterUniqueName", page: "1"})

    expect(io.string).not_to include("WalterUniqueName")
    expect(io.string).to include("[FILTERED]")
    expect(io.string).to include("postgres")
    expect(Hanami.app.config.logger.filters).to include("query", "email", "passw")
  end
end
