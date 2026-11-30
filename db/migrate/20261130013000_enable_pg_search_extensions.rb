# frozen_string_literal: true

class EnablePgSearchExtensions < ActiveRecord::Migration[8.1]
  def up
    enable_extension 'pg_trgm'
  end

  def down
    disable_extension 'pg_trgm'
  end
end