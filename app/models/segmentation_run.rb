# == Schema Information
#
# Table name: segmentation_runs
#
#  id                 :bigint           not null, primary key
#  analyzed_at        :datetime
#  error_message      :text(65535)
#  model              :string(255)      not null
#  status             :string(255)      default("waiting"), not null
#  thinking_level     :string(255)
#  title_instructions :text(65535)
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  user_id            :integer
#  work_id            :integer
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
class SegmentationRun < ApplicationRecord
  # See the warning in lib/gemini/model_support.rb before changing the model or thinking level (#6161)
  MODEL = 'gemini-3.7-flash'.freeze
  THINKING_LEVEL = 'medium'.freeze

  belongs_to :work, optional: true
  belongs_to :user, optional: true
  has_many :segmentation_items, dependent: :delete_all
  has_many :segmentation_logs, dependent: :delete_all

  enum :status, {
    waiting: 'waiting',
    analyzing: 'analyzing',
    ready: 'ready',
    failed: 'failed',
    discarded: 'discarded'
  }, default: :waiting

  # Being worked on in the background
  ACTIVE_STATUSES = %w[waiting analyzing].freeze
  # Holding the work: a new run can't start until this one is finished with or discarded
  UNFINISHED_STATUSES = (ACTIVE_STATUSES + %w[ready]).freeze

  scope :active, -> { where(status: ACTIVE_STATUSES) }
  scope :unfinished, -> { where(status: UNFINISHED_STATUSES) }

  validates :model, presence: true

  def active?
    ACTIVE_STATUSES.include?(status)
  end

  def unfinished?
    UNFINISHED_STATUSES.include?(status)
  end

  # Items in page order
  def items
    segmentation_items.joins(:page).order('pages.position')
  end

  # Cancels a run in the background or throws away its suggestions. A Gemini call already under way still
  # finishes, but its answer is dropped (Segmentation::Analyze).
  def discard!
    update!(status: :discarded) if unfinished?
  end

  def fail!(message)
    update!(status: :failed, error_message: AiTranscription::Lib::ErrorMessageSanitizer.sanitize(message.to_s).truncate(10_000))
  end
end
