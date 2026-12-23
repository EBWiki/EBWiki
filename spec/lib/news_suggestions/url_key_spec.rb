# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::UrlKey do
  it 'rejects out-of-range ports' do
    expect(described_class.call('https://example.com:65536/story')).to be_nil
    expect(described_class.call('https://example.com:65535/story')).to eq('example.com:65535/story')
  end

  it 'ignores a terminal DNS root dot' do
    expect(described_class.call('https://example.com./story')).to eq('example.com/story')
  end

  it 'gives the same key for trivially different forms of one address' do
    keys = [
      'https://www.Example.com/news/story/',
      'http://example.com/news/story',
      'https://example.com/news/story#comments',
      'https://example.com/news/story?utm_source=x&fbclid=y',
      'https://example.com/news/story?utm_source_platform=feed'
    ].map { |url| described_class.call(url) }

    expect(keys.uniq).to eq(['example.com/news/story'])
  end

  it 'keeps query parameters that identify the article, in a stable order' do
    expect(described_class.call('https://example.com/a?b=2&id=7&utm_medium=z'))
      .to eq('example.com/a?b=2&id=7')
  end

  it 'ignores empty query segments without discarding article parameters' do
    expect(described_class.call('https://example.com/a?&id=7&&ref=home&'))
      .to eq('example.com/a?id=7&ref=home')
  end

  it 'preserves the order of repeated values while sorting distinct parameters' do
    expect(described_class.call('https://example.com/a?ref=home&id=2&id=1'))
      .to eq('example.com/a?id=2&id=1&ref=home')
  end

  it 'keeps non-default ports and ignores explicit default ports' do
    expect(described_class.call('https://example.com:8443/a')).to eq('example.com:8443/a')
    expect(described_class.call('https://example.com:443/a')).to eq('example.com/a')
    expect(described_class.call('http://example.com:80/a')).to eq('example.com/a')
  end

  it 'returns nil for addresses that are not web links' do
    expect(described_class.call('http:///story')).to be_nil
    expect(described_class.call('javascript:alert(1)')).to be_nil
    expect(described_class.call('mailto:a@example.com')).to be_nil
    expect(described_class.call('not a url')).to be_nil
    expect(described_class.call(nil)).to be_nil
  end
end

RSpec.describe NewsSuggestions::UrlKey, 'with non-ASCII addresses' do
  it 'matches raw Unicode in paths and queries to the same encoded address' do
    raw = 'https://example.com/café?ville=Montréal'
    encoded = 'https://example.com/caf%c3%a9?ville=Montr%C3%A9al'

    expect([described_class.call(raw), described_class.call(encoded)].uniq)
      .to eq(['example.com/caf%C3%A9?ville=Montr%C3%A9al'])
  end

  it 'preserves encoded ASCII delimiters that give URLs different meanings' do
    expect(described_class.call('https://example.com/café%2Fstory'))
      .not_to eq(described_class.call('https://example.com/café/story'))
  end

  it 'matches percent-escaped ASCII bytes regardless of hex digit case' do
    lower = 'https://example.com/news%2fstory?id=7'
    upper = 'https://example.com/news%2Fstory?id=7'

    expect([described_class.call(lower), described_class.call(upper)].uniq)
      .to eq(['example.com/news%2Fstory?id=7'])
  end

  it 'decodes escaped unreserved characters but keeps escaped delimiters' do
    expect(described_class.call('https://example.com/news/%73tory?utm%5Fsource=x'))
      .to eq(described_class.call('https://example.com/news/story'))
    expect(described_class.call('https://example.com/news%2Fstory'))
      .to eq('example.com/news%2Fstory')
  end

  it 'returns nil for an address with broken bytes' do
    broken = (+"https://example.com/news/\xFF").force_encoding(Encoding::UTF_8)

    expect(described_class.call(broken)).to be_nil
    expect(described_class.call((+"https://example.com/news/\xFF").b)).to be_nil
  end

  it 'transcodes an address supplied in another known encoding' do
    latin1 = 'https://example.com/café'.encode(Encoding::ISO_8859_1)

    expect(described_class.call(latin1)).to eq(described_class.call('https://example.com/café'))
    expect(NewsSuggestions::Candidate.from_h(url: latin1).url).to eq('https://example.com/café')
  end

  it 'decodes escaped unreserved characters in the host' do
    expect(described_class.call('https://%65xample.com/story'))
      .to eq(described_class.call('https://example.com/story'))
  end

  it 'preserves repeated slashes when resolving a final dot segment' do
    expect(described_class.call('https://example.com/a//.')).to eq('example.com/a/')
    expect(described_class.call('https://example.com/a//b/..')).to eq('example.com/a/')
  end

  it 'rejects decoded host delimiters and invalid UTF-8' do
    expect(described_class.call('https://a%2Fb.example/story')).to be_nil
    expect(described_class.call('https://a%FF.example/story')).to be_nil
  end

  it 'gives an internationalized host the key of its ASCII form' do
    keys = ['https://bücher.example/story', 'https://BÜCHER.example/story',
            'https://b%C3%BCcher.example/story', 'https://xn--bcher-kva.example/story']
           .map { |url| described_class.call(url) }

    expect(keys.uniq).to eq(['xn--bcher-kva.example/story'])
  end

  it 'resolves dot segments, including escaped dots' do
    keys = ['https://example.com/news/../story', 'https://example.com/./story',
            'https://example.com/news/%2E%2E/story', 'https://example.com/story']
           .map { |url| described_class.call(url) }

    expect(keys.uniq).to eq(['example.com/story'])
  end

  it 'ignores fragments that URI parsing would reject' do
    expect(described_class.call('https://example.com/news/story#bad fragment'))
      .to eq('example.com/news/story')
  end

  it 'gives every spelling of one IPv6 address the same key' do
    keys = ['https://[2001:db8::1]/story', 'https://[2001:0db8:0:0:0:0:0:1]/story',
            'https://[2001:DB8::1]:443/story'].map { |url| described_class.call(url) }

    expect(keys.uniq).to eq(['[2001:db8::1]/story'])
  end

  it 'keeps the port on an IPv6 key when it is not the default' do
    expect(described_class.call('http://[2001:db8::1]:8080/story')).to eq('[2001:db8::1]:8080/story')
  end

  it 'normalizes a host-only URL even when it has a fragment' do
    urls = ['https://example.com', 'https://example.com/', 'https://example.com#notes']

    expect(urls.map { |url| described_class.call(url) }).to eq(['example.com'] * urls.size)
  end
end
