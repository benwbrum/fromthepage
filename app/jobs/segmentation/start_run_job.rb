class Segmentation::StartRunJob < ApplicationJob
  queue_as :ai_transcriptions

  # Launches paid AI transcription: never retried automatically
  retry_on StandardError, attempts: 1

  WAIT = 30.seconds

  # Waits for the run's work to be AI-transcribed, launching transcription for pages without it, then queues the
  # analysis. A run that fails here emails its owner, as Segmentation::AnalyzeJob does. Like AiWorkMetadata::StartRunJob, the delayed re-check needs a persistent queue (Solid Queue).
  def perform(user_id:, run_id:)
    run = SegmentationRun.find_by(id: run_id)
    return unless run&.waiting?

    work = run.work
    return run.fail!('The work for this run no longer exists') if work.nil?

    transcription = Segmentation::Lib::WorkTranscription
    # Pages added while waiting are transcribed too
    transcription.launch!(work, run.user || User.find(user_id)) unless transcription.in_progress?(work)

    if transcription.complete?(work)
      # Not if the owner cancelled meanwhile
      analyze(user_id, run) if run.start_analyzing!
    elsif run.reload.waiting?
      check_again(user_id, run)
    end
  rescue StandardError => e
    # A cancelled run stays cancelled, and the owner hears only about real failures
    run.notify_owner if run&.fail!(e.message)
    raise
  end

  private

  # A job that isn't queued raises, so the rescue above fails the run rather than leaving it stuck
  def analyze(user_id, run)
    job = Segmentation::AnalyzeJob.perform_later(user_id: user_id, run_id: run.id)
    Segmentation::Lib::Enqueue.check!(job, 'Could not queue the analysis')
  end

  def check_again(user_id, run)
    job = self.class.set(wait: WAIT).perform_later(user_id: user_id, run_id: run.id)
    Segmentation::Lib::Enqueue.check!(job, 'Could not queue the next transcription check')
  end
end
