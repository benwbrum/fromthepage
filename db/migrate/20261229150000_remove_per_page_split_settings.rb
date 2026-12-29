# Drops the settings of the per-page split flow that bulk splitting replaced (#6161).
#
# pages.is_first_page_candidate stays, ignored by Page, for a later maintenance window: pages has a FULLTEXT index,
# so MariaDB can't drop a column from it instantly and would rebuild the whole table, blocking page saves.
class RemovePerPageSplitSettings < ActiveRecord::Migration[7.2]
  COLUMNS = { works: :edit_metadata_after_split, collections: :allow_transcriber_segmentation }.freeze

  def up
    COLUMNS.each do |table, column|
      execute "ALTER TABLE #{table} DROP COLUMN #{column}, ALGORITHM=INSTANT"
    rescue ActiveRecord::StatementInvalid
      # Databases that can't drop it instantly (MySQL before 8.0.29) copy the table instead
      remove_column table, column
    end
  end

  def down
    COLUMNS.each { |table, column| add_column table, column, :boolean, default: false, null: false }
  end
end
