# Names of the explicit Gemini context caches a run uses for its subject heading prompts (#6139),
# keyed by subject heading field id. See AiWorkMetadata::Lib::SubjectHeadingCache.
class AddSubjectHeadingCachesToAiWorkMetadataRuns < ActiveRecord::Migration[7.2]
  def change
    add_column :ai_work_metadata_runs, :subject_heading_caches, :text
  end
end
