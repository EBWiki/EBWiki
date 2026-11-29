# frozen_string_literal: true

class CreateHarborAnnotationSamples < ActiveRecord::Migration[8.1]
  def change
    create_table :harbor_annotation_samples do |t|
      t.string :label, null: false
      t.timestamps
    end
  end
end
