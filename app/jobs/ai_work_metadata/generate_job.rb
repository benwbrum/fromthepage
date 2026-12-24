class AiWorkMetadata::GenerateJob < ApplicationJob
  queue_as :ai_work_metadata

  # AiWorkMetadata::Create enqueues this inside a transaction, before the attempt is committed.
  # Solid Queue shares the application database, so the job is stored in that same transaction,
  # together with the attempt. Other adapters, like the in-process :async one the F/OSS release
  # uses by default, run the job on another connection, which can't see the uncommitted attempt:
  # wait for the commit there.
  def self.enqueue_after_transaction_commit
    queue_adapter_name == 'solid_queue' ? :never : :always
  end

  retry_on StandardError, attempts: 1

  # All AI Work Metadata generation calls must go through this job
  # This job expects a valid ai_work_metadata db record to exist
  # For initializing AiWorkMetadata objects, use AiWorkMetadata::Create
  #
  # Drafts launched from the collection AI settings tab belong to an AiWorkMetadataRun. Those start
  # once the collection is AI-transcribed; the prompt is rebuilt here from the current text with the
  # run's reviewed examples.
  #
  # @params ai_work_metadata_id
  #   - valid ai_work_metadata record id to be used for generation
  def perform(user_id:, ai_work_metadata_id:)
    ai_work_metadata = AiWorkMetadata.find(ai_work_metadata_id)
    if ai_work_metadata.generation_configuration
      claimed = AiWorkMetadata.status_new.where(id: ai_work_metadata.id)
                              .update_all(status: :processing, updated_at: Time.current)
      return if claimed.zero?

      ai_work_metadata.reload
    end
    user = User.find_by(id: user_id)
    collection = ai_work_metadata.work.collection

    unless user && (user.admin? || user.like_owner?(collection))
      error_message = 'User has no permission to create AiWorkMetadata on this work'
      store_error!(ai_work_metadata, error_message)

      raise ArgumentError, error_message
    end

    run = ai_work_metadata.ai_work_metadata_run
    rebuild_prompt!(ai_work_metadata, run) if run

    result = AiWorkMetadata::Generate.new(ai_work_metadata: ai_work_metadata).call

    if result.success?
      result.ai_work_metadata.update!(status: :finished)
    else
      store_error!(result.ai_work_metadata, result.full_errors.message)

      raise result.full_errors
    end
  end

  private

  # A prompt that can't be rebuilt (the work's text is too long, say) fails the draft, rather than
  # leaving it new and its run running forever
  def rebuild_prompt!(ai_work_metadata, run)
    prompt = AiWorkMetadata::Lib::PromptBuilder.new(work: ai_work_metadata.work, examples: run.examples).build
    ai_work_metadata.update!(status: :processing, prompt: prompt)
  rescue StandardError => e
    ai_work_metadata.restore_attributes
    store_error!(ai_work_metadata, e.message)

    raise
  end

  def store_error!(ai_work_metadata, error_message)
    metadata = ai_work_metadata.metadata.is_a?(Hash) ? ai_work_metadata.metadata.dup : {}
    metadata['error_message'] = AiTranscription::Lib::ErrorMessageSanitizer.sanitize(error_message)
    ai_work_metadata.update!(status: :error, metadata: metadata)
  end
end
