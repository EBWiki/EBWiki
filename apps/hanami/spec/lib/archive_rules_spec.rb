# frozen_string_literal: true

RSpec.describe EbWiki::Archive::PublicLink do
  it "keeps an ordinary web address" do
    link = described_class.parse("https://example.com/story", title: "Story")

    expect(link).to eq({title: "Story", url: "https://example.com/story"})
  end

  it "drops script and credential addresses" do
    expect(described_class.parse("javascript:alert(1)", title: "Bad")).to be_nil
    expect(described_class.parse("https://user:secret@example.com", title: "Bad")).to be_nil
  end
end

RSpec.describe EbWiki::Archive::SearchQuery do
  it "rejects an empty search and a very long search" do
    expect(described_class.parse("  ").status).to eq(:empty)
    expect(described_class.parse("a" * 201).status).to eq(:too_long)
    expect(described_class.parse(" Walter   Scott ").text).to eq("Walter Scott")
  end
end

RSpec.describe EbWiki::Archive::CauseOfDeath do
  it "uses the public label for a known value" do
    expect(described_class.label("chemical_agents_or_weapons")).to eq("Chemical agents or weapons")
    expect(described_class.label(nil)).to be_nil
  end
end
