# frozen_string_literal: true

require 'rails_helper'
require 'timeout'

RSpec.describe 'Schema migration teardown with a concurrent connection' do
  before(:context) do
    @leased = Queue.new
    @release = Queue.new
    @cleared = Queue.new
    pool = ActiveRecord::Base.connection_pool
    leased = @leased
    release = @release
    cleared = @cleared

    @worker = Thread.new do
      pool.with_connection do |connection|
        original = connection.method(:clear_cache!)
        connection.define_singleton_method(:clear_cache!) do |*args, **kwargs|
          cleared << true
          original.call(*args, **kwargs)
        end
        leased << connection
        release.pop
      ensure
        connection&.singleton_class&.remove_method(:clear_cache!)
      end
    end

    @other_connection = Timeout.timeout(10) { @leased.pop }
  end

  after(:context) do
    was_cleared = !@cleared.empty?
    @release << true
    Timeout.timeout(10) { @worker.value }
    raise 'Teardown cleared a connection leased by another thread' if was_cleared
  end

  it 'keeps another thread leased until all example teardown has finished' do
    expect(@other_connection).not_to eq(ActiveRecord::Base.connection_pool.lease_connection)
  end
end
