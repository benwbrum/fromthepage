# AI metadata drafts for the works a split created (#6161)
class AddSegmentationRunToAiWorkMetadataRuns < ActiveRecord::Migration[7.2]
  def change
    add_reference :ai_work_metadata_runs, :segmentation_run, type: :bigint, foreign_key: { on_delete: :nullify }
  end
end
