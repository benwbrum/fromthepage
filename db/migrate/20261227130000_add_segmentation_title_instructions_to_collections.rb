# The title instructions an owner last used to split a work in this collection, prefilled for the next work (#6161)
class AddSegmentationTitleInstructionsToCollections < ActiveRecord::Migration[7.2]
  def change
    add_column :collections, :segmentation_title_instructions, :text
  end
end
