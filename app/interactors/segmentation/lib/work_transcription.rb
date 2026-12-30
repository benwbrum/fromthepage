# Segmentation reads every page's AI transcript, so a work's pages are AI-transcribed before its run is analyzed,
# the way AiWorkMetadata::Lib::CollectionTranscription does for a collection. Pages whose transcription failed
# don't hold the run up; they are sent with no text.
module Segmentation::Lib::WorkTranscription
  module_function

  # Pages that have never been sent for AI transcription
  def untranscribed_pages(work)
    sent = AiTranscription.where(page_id: work.pages.select(:id)).where.not(status: :new).select(:page_id)
    work.pages.reorder(nil).where.not(id: sent)
  end

  # A latest transcription still `new` was never launched: it counts as untranscribed, so launch! picks it up
  def in_progress?(work)
    latest(work).where(status: %w[queued processing]).exists?
  end

  def complete?(work)
    !in_progress?(work) && !untranscribed_pages(work).exists?
  end

  # Launches AI transcription for the work's pages without it, as the work's AI tab does. BulkCreate marks their
  # transcriptions processing, so if the job can't be queued they go back to new: otherwise they would look in
  # progress forever, with no worker to finish them.
  def launch!(work, user)
    page_ids = untranscribed_pages(work).pluck(:id)
    return false if page_ids.empty?

    scope = { work_ids: [work.id] }
    result = AiTranscription::BulkCreate.new(collection: work.collection, user: user, scope: scope).call
    raise result.full_errors unless result.success?

    begin
      job = AiTranscription::BulkGenerateJob.perform_later(collection_id: work.collection_id, user_id: user.id, scope: scope)
      Segmentation::Lib::Enqueue.check!(job, 'Could not queue the transcription')
    rescue StandardError
      AiTranscription.where(page_id: page_ids, status: :processing).update_all(status: :new)
      raise
    end
    true
  end

  def latest(work)
    latest_ids = AiTranscription.where(page_id: work.pages.select(:id)).select('MAX(id) AS id').group(:page_id)
    AiTranscription.joins("INNER JOIN (#{latest_ids.to_sql}) latest ON latest.id = ai_transcriptions.id")
  end
end
