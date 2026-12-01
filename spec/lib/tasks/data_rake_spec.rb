# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

def with_env(vars)
  saved = vars.keys.to_h { |key| [key.to_s, ENV.fetch(key.to_s, nil)] }
  vars.each { |key, value| value.nil? ? ENV.delete(key.to_s) : ENV[key.to_s] = value }
  yield
ensure
  saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
end

describe 'data:counts' do
  include_context 'rake'

  before { create(:case) }

  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  it 'prints the counts as JSON' do
    output = capture_stdout { subject.invoke }
    expect(JSON.parse(output)['counts']['cases']).to eq(Case.count)
  end

  it 'also writes the counts to OUT' do
    path = File.join(@dir, 'counts.json')
    with_env(OUT: path) { capture_stdout { subject.invoke } }
    expect(JSON.parse(File.read(path))['counts']['cases']).to eq(Case.count)
  end

  it 'does not change any row' do
    expect { capture_stdout { subject.invoke } }
      .not_to(change { [Case.count, User.count, Follow.count, PaperTrail::Version.count] })
  end

  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end
end

describe 'data:compare' do
  include_context 'rake'

  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  def write_counts(name, counts)
    File.join(@dir, name).tap do |path|
      File.write(path, JSON.generate('counts' => counts))
    end
  end

  it 'passes when the counts match' do
    left = write_counts('left.json', 'cases' => 3)
    right = write_counts('right.json', 'cases' => 3)
    expect do
      with_env(LEFT: left, RIGHT: right) { subject.invoke }
    end.to output(/All counts match\./).to_stdout
  end

  it 'exits with an error when a count differs' do
    left = write_counts('left.json', 'cases' => 3)
    right = write_counts('right.json', 'cases' => 2)
    expect do
      with_env(LEFT: left, RIGHT: right) { subject.invoke }
    end.to raise_error(SystemExit).and output(/MISMATCH/).to_stdout
  end

  it 'exits with an error when LEFT is missing' do
    expect do
      with_env(LEFT: nil, RIGHT: 'x.json') { subject.invoke }
    end.to raise_error(SystemExit)
  end
end
