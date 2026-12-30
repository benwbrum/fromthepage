# Review state for splitting a work (#6161): an AI break the owner merged away is kept as removed, so splitting
# there again brings back its AI title, and the run remembers the page the owner was reviewing
class AddReviewStateToSegmentation < ActiveRecord::Migration[7.2]
  def change
    add_column :segmentation_items, :removed, :boolean, default: false, null: false
    add_column :segmentation_runs, :review_position, :integer
  end
end
