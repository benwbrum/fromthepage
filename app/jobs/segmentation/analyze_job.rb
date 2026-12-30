class Segmentation::AnalyzeJob < ApplicationJob
  queue_as :ai_transcriptions

  # Calls Gemini, which is paid: never retried automatically
  retry_on StandardError, attempts: 1

  # Emails the run's owner when its suggestions are ready to review, or when it fails. A run discarded while
  # Gemini was working stays discarded and sends nothing.
  def perform(user_id:, run_id:)
    run = SegmentationRun.find_by(id: run_id)
    return unless run&.analyzing?

    result = Segmentation::Analyze.new(run: run).call
    if result.success?
      run.reload.notify_owner
      return
    end
    return unless run.fail!(result.full_errors.message)

    run.notify_owner
    raise result.full_errors
  end
end
