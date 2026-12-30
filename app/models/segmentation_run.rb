# == Schema Information
#
# Table name: segmentation_runs
#
#  id                       :bigint           not null, primary key
#  analyzed_at              :datetime
#  error_message            :text(65535)
#  model                    :string(255)      not null
#  review_position          :integer
#  source_identifier        :string(255)
#  source_page_count        :integer
#  source_title             :string(1028)
#  source_uploaded_filename :string(255)
#  status                   :string(255)      default("waiting"), not null
#  thinking_level           :string(255)
#  title_instructions       :text(65535)
#  works_created_at         :datetime
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  source_work_id           :integer
#  user_id                  :integer
#  work_id                  :integer
#
# Indexes
#
#  index_segmentation_runs_on_user_id             (user_id)
#  index_segmentation_runs_on_work_id_and_status  (work_id,status)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#  fk_rails_...  (work_id => works.id) ON DELETE => nullify
#
# One attempt to split a work into several works (#6161). The work's AI transcripts are sent to Gemini in one
# call (or in overlapping windows, for long works), which proposes where each item starts and drafts its title.
# Each proposal is a SegmentationItem; each Gemini call is a SegmentationLog.
#
# Statuses:
# - waiting:   created; the work's pages are being AI-transcribed first (Segmentation::StartRunJob)
# - analyzing: the transcripts are with Gemini (Segmentation::AnalyzeJob)
# - ready:     items are ready for the owner to review
# - failed:    analysis failed; error_message says why
# - discarded: the owner cancelled it or threw its suggestions away
# - creating:  the owner accepted the suggestions; Segmentation::CreateWorksJob is creating the works
# - created:   the works exist; each item's work is the work it became
#
# When the works are created the run keeps a snapshot of the source work (source_*), so exports can still name the
# original after it is renamed or deleted.
class SegmentationRun < ApplicationRecord
  # See the warning in lib/gemini/model_support.rb before changing the model or thinking level (#6161)
  MODEL = 'gemini-3.7-flash'.freeze
  THINKING_LEVEL = 'medium'.freeze

  belongs_to :work, optional: true
  belongs_to :user, optional: true
  has_many :segmentation_items, dependent: :delete_all
  has_many :segmentation_logs, dependent: :delete_all
  # AI metadata drafts for the works the run created (AiWorkMetadata::StartRun, kind split)
  has_many :ai_work_metadata_runs, dependent: :nullify

  enum :status, {
    waiting: 'waiting',
    analyzing: 'analyzing',
    ready: 'ready',
    failed: 'failed',
    discarded: 'discarded',
    creating: 'creating',
    created: 'created'
  }, default: :waiting

  # Being analyzed in the background
  ACTIVE_STATUSES = %w[waiting analyzing].freeze
  # Can still be cancelled or thrown away, or fail
  DISCARDABLE_STATUSES = (ACTIVE_STATUSES + %w[ready]).freeze
  # Holding the work: a new run can't start until this one is finished with or discarded
  UNFINISHED_STATUSES = (DISCARDABLE_STATUSES + %w[creating]).freeze

  scope :active, -> { where(status: ACTIVE_STATUSES) }
  scope :unfinished, -> { where(status: UNFINISHED_STATUSES) }

  validates :model, presence: true

  def active?
    ACTIVE_STATUSES.include?(status)
  end

  def unfinished?
    UNFINISHED_STATUSES.include?(status)
  end

  # The proposed works, in page order: items the owner merged away are left out
  def items
    segmentation_items.kept.joins(:page).order('pages.position')
  end

  # Status changes go through transition!, so the owner's cancel or discard and the background jobs can't overwrite
  # each other: each checks the run's current status under a row lock and returns whether it moved the run.
  def transition!(from:, to:, **attributes)
    with_lock do
      next false unless Array(from).map(&:to_s).include?(status)

      update!(status: to, **attributes)
      true
    end
  end

  # The transcription is done: hand the run to Segmentation::AnalyzeJob
  def start_analyzing!
    transition!(from: :waiting, to: :analyzing)
  end

  # Cancels a run in the background or throws away its suggestions. A Gemini call already under way still
  # finishes, but no further window is sent and the answer is dropped (Segmentation::Analyze).
  def discard!
    transition!(from: DISCARDABLE_STATUSES, to: :discarded)
  end

  # Leaves a discarded run discarded
  def fail!(message)
    transition!(from: DISCARDABLE_STATUSES, to: :failed, error_message: clean_error(message))
  end

  # Creating the works failed and changed nothing: the owner can review again and retry
  def reopen_for_review!(message)
    transition!(from: :creating, to: :ready, error_message: clean_error(message))
  end

  # The works this run created, in page order
  def created_works
    Work.where(id: segmentation_items.where.not(work_id: nil).select(:work_id)).reorder(:id)
  end

  # The latest AI metadata run drafting this run's works
  def metadata_run
    ai_work_metadata_runs.order(:id).last
  end

  # Emails the owner that the run is ready to review or has failed. The email is dropped if the run has moved on
  # by the time it is sent (UserMailer#segmentation_run_finished).
  def notify_owner
    return unless user && work && (ready? || failed?)

    UserMailer.segmentation_run_finished(self, status).deliver_later
  end

  private

  def clean_error(message)
    AiTranscription::Lib::ErrorMessageSanitizer.sanitize(message.to_s).truncate(10_000)
  end
end
