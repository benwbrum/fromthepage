class CoverDeedStatistics < ActiveRecord::Migration[7.2]
  def up
    # Build both indexes in one pass over the wide deeds table. Allow an
    # operator to build them ahead of the deploy on a busy installation.
    execute <<~SQL
      ALTER TABLE deeds WAIT 5
        ADD INDEX IF NOT EXISTS idx_deeds_on_collection_user_created_type (collection_id, user_id, created_at, deed_type),
        ADD INDEX IF NOT EXISTS idx_deeds_on_created_type_user_collection (created_at, deed_type, user_id, collection_id),
        ALGORITHM=INPLACE, LOCK=NONE
    SQL
  end

  def down
    execute <<~SQL
      ALTER TABLE deeds WAIT 5
        DROP INDEX IF EXISTS idx_deeds_on_collection_user_created_type,
        DROP INDEX IF EXISTS idx_deeds_on_created_type_user_collection,
        ALGORITHM=INPLACE, LOCK=NONE
    SQL
  end
end
