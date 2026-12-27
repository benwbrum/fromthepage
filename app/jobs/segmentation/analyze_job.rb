class Segmentation::AnalyzeJob < ApplicationJob
  queue_as :ai_transcriptions

  # Calls Gemini, which is paid: never retried automatically
  retry_on StandardError, attempts: 1

  def perform(user_id:, run_id:)
    run = SegmentationRun.find_by(id: run_id)
    return unless run&.analyzing?

    result = Segmentation::Analyze.new(run: run).call
    return if result.success?

    run.fail!(result.full_errors.message)
    raise result.full_errors
  end
end
