# frozen_string_literal: true

RSpec.describe "Case pages", type: :request do
  it "lists a case and opens its page" do
    state_id = insert_state
    user_id = insert_user(name: "Ada Editor", email: "hidden-reader@example.test")
    case_id = insert_case(
      title: "Walter Scott",
      slug: "walter-scott",
      city: "North Charleston",
      state_id: state_id,
      date: Date.new(2015, 4, 4),
      cause_of_death: "shooting",
      blurb: "A traffic stop in North Charleston.",
      overview: "Overview that stays text."
    )
    now = Time.now.utc
    connection[:subjects].insert(name: "Walter Scott", age: 50, case_id: case_id, created_at: now, updated_at: now)
    agency_id = connection[:agencies].insert(name: "North Charleston Police", created_at: now, updated_at: now)
    connection[:case_agencies].insert(case_id: case_id, agency_id: agency_id, created_at: now, updated_at: now)
    connection[:links].insert(
      url: "https://example.com/report",
      title: "News report",
      linkable_type: "Case",
      linkable_id: case_id,
      created_at: now,
      updated_at: now
    )
    connection[:links].insert(
      url: "javascript:alert(1)",
      title: "Script",
      linkable_type: "Case",
      linkable_id: case_id,
      created_at: now,
      updated_at: now
    )
    connection[:comments].insert(
      content: "A public comment.",
      commentable_type: "Case",
      commentable_id: case_id,
      user_id: user_id,
      created_at: now,
      updated_at: now
    )

    get "/"
    expect(last_response.status).to eq(200)
    expect(last_response.body).to include("Walter Scott")
    expect(last_response.body).to include("This is a preview")

    get "/cases/walter-scott"
    expect(last_response.status).to eq(200)
    expect(last_response.body).to include("North Charleston Police")
    expect(last_response.body).to include("News report")
    expect(last_response.body).to include("A public comment.")
    expect(last_response.body).to include("Ada Editor")
    expect(last_response.body).to include("Shooting")
    expect(last_response.body).not_to include("hidden-reader@example.test")
    expect(last_response.body).not_to include("javascript:")
  end

  it "returns not found for an unknown case" do
    get "/cases/does-not-exist"

    expect(last_response.status).to eq(404)
  end

  it "does not create a case from a POST" do
    insert_case(slug: "already-here", title: "Already here")

    post "/cases", title: "Injected"

    expect(last_response.status).to eq(405)
    expect(connection[:cases].count).to eq(1)
  end

  it "paginates the case list" do
    13.times do |index|
      insert_case(
        title: "Case #{index}",
        slug: "case-#{index}",
        date: Date.new(2020, 1, 1) + index
      )
    end

    get "/cases", page: 2

    slugs = last_response.body.scan(%r{href="/cases/(case-\d+)"}).flatten.uniq
    expect(last_response.status).to eq(200)
    expect(last_response.body).to include("Page 2 of 2")
    expect(slugs).to include("case-0")
    expect(slugs).not_to include("case-1")
  end

  it "shows an empty database without an error" do
    get "/"

    expect(last_response.status).to eq(200)
    expect(last_response.body).to include("No cases have been loaded")
  end
end
