class AddGenerationConfigurationToAiWorkMetadata < ActiveRecord::Migration[7.2]
  def change
    add_column :ai_work_metadata, :generation_configuration, :text, size: :medium
  end
end
