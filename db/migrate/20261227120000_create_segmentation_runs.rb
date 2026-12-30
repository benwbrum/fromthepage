# Whole-work segmentation (#6161): one run per split attempt, one item per proposed work, and one
# segmentation log per Gemini call instead of per page.
class CreateSegmentationRuns < ActiveRecord::Migration[7.2]
  def change
    create_table :segmentation_runs do |t|
      t.integer :work_id
      t.integer :user_id
      t.string :status, null: false, default: 'waiting'
      t.text :title_instructions
      t.string :model, null: false
      t.string :thinking_level
      t.text :error_message
      t.datetime :analyzed_at
      t.timestamps
    end
    add_index :segmentation_runs, %i[work_id status]
    add_index :segmentation_runs, :user_id
    add_foreign_key :segmentation_runs, :works, on_delete: :nullify
    add_foreign_key :segmentation_runs, :users, on_delete: :nullify

    # An item is a proposed work, identified by its first page. Deleting that page drops the item.
    create_table :segmentation_items do |t|
      t.bigint :segmentation_run_id, null: false
      t.integer :page_id, null: false
      t.string :ai_title, limit: 1028
      t.string :title, limit: 1028
      t.string :break_source, null: false, default: 'ai'
      t.string :title_source, null: false, default: 'ai'
      t.timestamps
    end
    add_index :segmentation_items, %i[segmentation_run_id page_id], unique: true
    add_index :segmentation_items, :page_id
    add_foreign_key :segmentation_items, :segmentation_runs, on_delete: :cascade
    add_foreign_key :segmentation_items, :pages, on_delete: :cascade

    change_column_null :segmentation_logs, :page_id, true
    add_column :segmentation_logs, :segmentation_run_id, :bigint
    add_column :segmentation_logs, :first_position, :integer
    add_column :segmentation_logs, :last_position, :integer
    add_column :segmentation_logs, :response, :text, size: :medium
    add_index :segmentation_logs, :segmentation_run_id
    add_foreign_key :segmentation_logs, :segmentation_runs, on_delete: :cascade
  end
end
