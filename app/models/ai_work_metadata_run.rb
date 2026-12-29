# == Schema Information
#
# Table name: ai_work_metadata_runs
#
#  id                     :bigint           not null, primary key
#  example_work_ids       :text(65535)
#  kind                   :string(255)      not null
#  started_at             :datetime
#  subject_heading_caches :text(65535)
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#  collection_id          :integer          not null
#  segmentation_run_id    :bigint
#  user_id                :integer
#
# Indexes
#
#  index_ai_work_metadata_runs_on_collection_id        (collection_id)
#  index_ai_work_metadata_runs_on_segmentation_run_id  (segmentation_run_id)
#  index_ai_work_metadata_runs_on_user_id              (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (collection_id => collections.id) ON DELETE => cascade
#  fk_rails_...  (segmentation_run_id => segmentation_runs.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#

# One launch of AI metadata drafting from the collection AI settings tab.
#
# - sample:    drafts the collection's sample set (SubjectHeadings::CreateSampleSet) for the owner to review
# - remainder: drafts every work outside the sample, using the reviewed sample works as prompt examples
# - all:       drafts every work without examples (the owner skipped the sample)
# - split:     drafts the works a split created (segmentation_run), each with its title as reviewed in the split
#
# Drafts need an AI transcription of every page, so a run first waits for the collection's AI
# transcription to finish (see AiWorkMetadata::StartRunJob). A split run starts at once: its pages were
# AI-transcribed before the split was analyzed. started_at is set once its drafts are queued.
class AiWorkMetadataRun < ApplicationRecord
  KINDS = %w[sample remainder all split].freeze

  belongs_to :collection
  belongs_to :user, optional: true
  belongs_to :segmentation_run, optional: true
  has_many :ai_work_metadata, class_name: 'AiWorkMetadata', dependent: :nullify
  serialize :example_work_ids, coder: JSON
  # Explicit Gemini context caches for the run's subject heading prompts, keyed by field id
  # ({ 'name', 'model', 'digest', 'expires_at' }); see AiWorkMetadata::Lib::SubjectHeadingCache
  serialize :subject_heading_caches, coder: JSON

  validates :kind, inclusion: { in: KINDS }

  KINDS.each do |kind|
    define_method(:"#{kind}?") { self.kind == kind }
  end

  def example_work_ids
    super || []
  end

  def subject_heading_caches
    super || {}
  end

  # The draft prompt for one of the run's works
  def prompt_for(work)
    AiWorkMetadata::Lib::PromptBuilder.new(work: work, examples: examples, reviewed_title: (work.title if split?)).build
  end

  def examples
    @examples ||= AiWorkMetadata::Lib::Examples.new(collection: collection, work_ids: example_work_ids)
  end

  # Waiting for the collection's AI transcription before choosing works and drafting
  def waiting?
    started_at.nil?
  end

  # Work counts in the run's four progress states (new = not started, processing = in progress).
  def counts
    statuses = ai_work_metadata.group(:status).count
    { finished: statuses['finished'].to_i, in_progress: statuses['processing'].to_i,
      failed: statuses['error'].to_i, not_started: statuses['new'].to_i }
  end

  def running?
    waiting? || ai_work_metadata.where(status: %w[new processing]).exists?
  end

  def failed_records
    ai_work_metadata.status_error.includes(:work).order(updated_at: :desc).limit(AiWorkMetadata::MAX_FAILED_ERRORS)
  end
end
