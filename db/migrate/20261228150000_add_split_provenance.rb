# Creating the works a split proposes (#6161). Each split page records the work it was first split from (by run)
# and its position there, and the run keeps a snapshot of the source, so exports can trace a page back to the
# original even after pages are reordered or the original work is deleted. Provenance lives in its own table so
# that the large pages and works tables need no change.
class AddSplitProvenance < ActiveRecord::Migration[7.2]
  def change
    create_table :page_origins do |t|
      t.integer :page_id, null: false, index: { unique: true }
      t.references :segmentation_run, type: :bigint, null: false, foreign_key: { on_delete: :cascade }
      t.integer :original_position, null: false
      t.timestamps
    end
    add_foreign_key :page_origins, :pages, on_delete: :cascade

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
