# frozen_string_literal: true

RSpec.describe "Map", type: :request do
  it "lists cases that have coordinates and skips cases that do not" do
    insert_case(title: "Mapped Case", slug: "mapped-case", latitude: 32.85, longitude: -79.97)
    insert_case(title: "Unmapped Case", slug: "unmapped-case", latitude: nil, longitude: nil)

    get "/maps"

    expect(last_response.status).to eq(200)
    expect(last_response.body).to include("Mapped Case")
    expect(last_response.body).to include("32.85")
    expect(last_response.body).not_to include("Unmapped Case")
    expect(last_response.body).to include("case-locations")
  end

  it "escapes a title inside the map data" do
    insert_case(
      title: "<script>alert(1)</script>",
      slug: "tagged-case",
      latitude: 1.0,
      longitude: 2.0
    )

    get "/maps"

    expect(last_response.body).not_to include("<script>alert(1)</script>")
    expect(last_response.body).to include("\\u003cscript\\u003e")
  end
end
