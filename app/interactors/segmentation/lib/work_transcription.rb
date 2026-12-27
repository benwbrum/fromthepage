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

  # Launches AI transcription for the work's pages without it, as the work's AI tab does
  def launch!(work, user)
    return false unless untranscribed_pages(work).exists?

    scope = { work_ids: [work.id] }
    result = AiTranscription::BulkCreate.new(collection: work.collection, user: user, scope: scope).call
    raise result.full_errors unless result.success?

    AiTranscription::BulkGenerateJob.perform_later(collection_id: work.collection_id, user_id: user.id, scope: scope)
    true
  end

  def latest(work)
    latest_ids = AiTranscription.where(page_id: work.pages.select(:id)).select('MAX(id) AS id').group(:page_id)
    AiTranscription.joins("INNER JOIN (#{latest_ids.to_sql}) latest ON latest.id = ai_transcriptions.id")
  end
end
