# Prompts carry the work's full transcription and reasoning carries every call's thinking, so both
# outgrow TEXT (64 KB) on long works (#6145).
class WidenAiWorkMetadataPromptAndReasoning < ActiveRecord::Migration[7.2]
  def up
    change_column :ai_work_metadata, :prompt, :text, size: :medium
    change_column :ai_work_metadata, :reasoning, :text, size: :medium
  end

  def down
    change_column :ai_work_metadata, :prompt, :text
    change_column :ai_work_metadata, :reasoning, :text
  end
end
