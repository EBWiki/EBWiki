# frozen_string_literal: true

RSpec.describe "Health checks", type: :request do
  it "answers a liveness check without a database error" do
    get "/up"

    expect(last_response.status).to eq(200)
    expect(JSON.parse(last_response.body)).to eq("status" => "ok")
  end

  it "answers a readiness check when postgres is up" do
    get "/health"

    body = JSON.parse(last_response.body)
    expect(last_response.status).to eq(200)
    expect(body["status"]).to eq("ok")
    expect(body["checks"]["postgres"]["status"]).to eq("ok")
    expect(body["checks"]["postgres"]).to have_key("latency_ms")
    expect(body).not_to have_key("error")
  end

  it "adds a revision only when the value looks like a release id" do
    ENV["DEPLOY_REV"] = "abc1234"
    get "/health"
    expect(JSON.parse(last_response.body)["deploy_rev"]).to eq("abc1234")

    ENV["DEPLOY_REV"] = "postgres://secret"
    get "/health"
    expect(JSON.parse(last_response.body)).not_to have_key("deploy_rev")
  ensure
    ENV.delete("DEPLOY_REV")
  end
end
