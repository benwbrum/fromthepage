class Segmentation::CreateWorksJob < ApplicationJob
  queue_as :default

  # A failed run is back in review: the owner retries
  retry_on StandardError, attempts: 1

  # Creates the works an owner accepted (Segmentation::CreateWorks). Creation is all or none, so a run that fails
  # goes back to ready, with error_message saying why, for the owner to try again.
  def perform(user_id:, run_id:)
    run = SegmentationRun.find_by(id: run_id)
    return unless run&.creating?

    result = Segmentation::CreateWorks.new(run: run).call
    return if result.success?

    # The rolled-back changes are still on the record
    run.reload.reopen_for_review!(result.full_errors.message)
    raise result.full_errors
  end
end
