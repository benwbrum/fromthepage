class AddCheckpointsToSubjectHeadingValidations < ActiveRecord::Migration[7.2]
  def change
    add_column :subject_heading_validations, :checkpoint, :text, limit: 4.gigabytes - 1
    add_column :subject_heading_validations, :worker_attempt, :string
  end
end
