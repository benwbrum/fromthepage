# Creating the works a split proposes (#6161). Each work remembers the first split of the work it came from and
# where its pages sat in that work, and the run keeps a snapshot of the source, so exports can trace a page back to
# the original even after the original work is deleted.
class AddSplitProvenance < ActiveRecord::Migration[7.2]
  def change
    change_table :works, bulk: true do |t|
      t.references :segmentation_run, type: :bigint, foreign_key: { on_delete: :nullify }
      t.integer :split_from_position
      t.integer :split_page_count
    end

    change_table :segmentation_runs, bulk: true do |t|
      t.integer :source_work_id
      t.string :source_title, limit: 1028
      t.string :source_identifier
      t.string :source_uploaded_filename
      t.integer :source_page_count
      t.datetime :works_created_at
    end

    add_reference :segmentation_items, :work, type: :integer, foreign_key: { on_delete: :nullify }
  end
end
