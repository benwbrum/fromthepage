class Segmentation::AnalyzeJob < ApplicationJob
  queue_as :ai_transcriptions

  # Calls Gemini, which is paid: never retried automatically
  retry_on StandardError, attempts: 1

  # Emails the run's owner when its suggestions are ready to review, or when it fails. A run discarded while
  # Gemini was working sends nothing.
  def perform(user_id:, run_id:)
    run = SegmentationRun.find_by(id: run_id)
    return unless run&.analyzing?

    result = Segmentation::Analyze.new(run: run).call
    if result.success?
      run.reload
      notify(run) if run.ready?
      return
    end

    run.fail!(result.full_errors.message)
    notify(run)
    raise result.full_errors
  end

  private

  def notify(run)
    UserMailer.segmentation_run_finished(run).deliver_later if run.user && run.work
  end
end
