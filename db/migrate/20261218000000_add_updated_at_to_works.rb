class AddUpdatedAtToWorks < ActiveRecord::Migration[7.2]
  class WorkRow < ActiveRecord::Base
    self.table_name = 'works'
  end

  def up
    add_column :works, :updated_at, :datetime, precision: 6
    # Allow inserts from processes that still have the previous schema cached.
    change_column_default :works, :updated_at, -> { 'CURRENT_TIMESTAMP(6)' }

    # Use the last known activity without running Work callbacks on every row.
    WorkRow.where(updated_at: nil).in_batches(of: 10_000) do |batch|
      batch.update_all('updated_at = COALESCE(most_recent_deed_created_at, created_on, UTC_TIMESTAMP(6))')
    end

    change_column_null :works, :updated_at, false, Time.current
  end

  def down
    remove_column :works, :updated_at
  end
end
