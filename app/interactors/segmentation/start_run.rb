# Starts splitting a work into several works (#6161): records a SegmentationRun and queues
# Segmentation::StartRunJob, which AI-transcribes any untranscribed pages and then has the run analyzed.
#
# @params work: required
# @params user: required - must own the work, in a collection whose owner has segmentation enabled
# @params title_instructions: optional - the owner's title convention (Segmentation::Lib::PromptBuilder::DEFAULT_INSTRUCTIONS if blank)
class Segmentation::StartRun < ApplicationInteractor
  attr_accessor :run

  def initialize(work:, user:, title_instructions: nil)
    @work = work
    @user = user
    @title_instructions = title_instructions

    super
  end

  def perform
    raise ArgumentError, 'Only the owner can split this work' unless @user&.like_owner?(@work)
    raise ArgumentError, 'Splitting works is not enabled for this collection' unless @work.collection&.segmentation_feature_enabled?
    raise ArgumentError, 'This work has too few pages to split' if @work.pages.count < 2

    @work.with_lock do
      raise ArgumentError, 'This work is already being split' if @work.segmentation_runs.active.exists?

      @run = @work.segmentation_runs.create!(
        user: @user,
        title_instructions: @title_instructions.presence || Segmentation::Lib::PromptBuilder::DEFAULT_INSTRUCTIONS,
        model: SegmentationRun::MODEL,
        thinking_level: SegmentationRun::THINKING_LEVEL
      )
    end

    enqueue
  end

  private

  # A run left waiting with no job to advance it would block the work, so it fails if it can't be queued
  def enqueue
    job = Segmentation::StartRunJob.perform_later(user_id: @user.id, run_id: @run.id)
    raise 'Could not queue this work for splitting' unless job.is_a?(ActiveJob::Base) && job.successfully_enqueued?
  rescue StandardError => e
    @run.fail!(e.message)
    raise
  end
end
