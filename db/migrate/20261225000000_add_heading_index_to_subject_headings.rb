class AddHeadingIndexToSubjectHeadings < ActiveRecord::Migration[7.2]
  # Supports the metadata form's prefix search over a field's vocabulary. heading is a varchar(1000),
  # too long for a full utf8mb4 index key, so only its first 191 characters are indexed.
  def change
    add_index :subject_headings, [:subject_heading_inventory_id, :heading],
              length: { heading: 191 }, name: 'index_headings_on_inventory_and_heading'
  end
end
