class AddPublicRelationshipGraphToDocumentSets < ActiveRecord::Migration[7.2]
  def up
    add_column :document_sets, :public_relationship_graph, :boolean, default: false, null: false

    # Omeka already uses this set's graph URLs for the public CWGK edition.
    execute <<~SQL
      UPDATE document_sets
      INNER JOIN users ON users.id = document_sets.owner_user_id
      SET document_sets.public_relationship_graph = TRUE
      WHERE users.slug = 'khs' AND document_sets.slug = 'migrated-from-mashbill'
    SQL
  end

  def down
    remove_column :document_sets, :public_relationship_graph
  end
end
