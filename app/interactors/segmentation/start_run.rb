# Starts splitting a work into several works (#6161): records a SegmentationRun and queues
# Segmentation::StartRunJob, which AI-transcribes any untranscribed pages and then has the run analyzed.
# The title instructions are also saved on the collection, to prefill the next split there.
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
      raise ArgumentError, 'This work is already being split' if @work.segmentation_runs.unfinished.exists?

      instructions = @title_instructions.to_s.strip.presence || Segmentation::Lib::PromptBuilder::DEFAULT_INSTRUCTIONS
      @run = @work.segmentation_runs.create!(
        user: @user,
        title_instructions: instructions,
        model: SegmentationRun::MODEL,
        thinking_level: SegmentationRun::THINKING_LEVEL
      )
      @work.collection.update_column(:segmentation_title_instructions, instructions)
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
