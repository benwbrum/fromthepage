# Accepts a reviewed split (#6161): checks every proposed work has a usable title, then hands the run to
# Segmentation::CreateWorksJob. Review stops here: the run is creating until the job finishes, or ready again
# (with error_message saying why) if it fails.
#
# @params run: required - a ready SegmentationRun
# @params user: required - must own the run's work
class Segmentation::StartCreatingWorks < ApplicationInteractor
  include Segmentation::Lib::Review

  # Work validates its title's length; checking here names the works to fix
  MIN_TITLE_LENGTH = 3

  def initialize(run:, user:)
    @run = run
    @user = user

    super
  end

  def perform
    with_reviewable_run(@run, @user) do
      check_titles
      @run.update!(status: :creating, error_message: nil)
    end

    enqueue
  end

  private

  def check_titles
    short = @run.items.each_with_index.filter_map do |item, index|
      index + 1 if item.title.to_s.length < MIN_TITLE_LENGTH
    end
    return if short.empty?

    raise ArgumentError, "Every work needs a title of at least #{MIN_TITLE_LENGTH} characters. Works to fix: #{short.join(', ')}"
  end

  # A run left creating with no job to finish it would block the work, so it goes back to ready
  def enqueue
    job = Segmentation::CreateWorksJob.perform_later(user_id: @user.id, run_id: @run.id)
    raise 'Could not queue the works for creating' unless job.is_a?(ActiveJob::Base) && job.successfully_enqueued?
  rescue StandardError => e
    @run.reopen_for_review!(e.message)
    raise
  end
end
