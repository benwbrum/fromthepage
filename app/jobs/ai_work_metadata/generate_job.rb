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
    run = ai_work_metadata.ai_work_metadata_run

    # Every way this draft can end, including the permission check, may make it the run's last
    begin
      unless user && (user.admin? || user.like_owner?(collection))
        error_message = 'User has no permission to create AiWorkMetadata on this work'
        store_error!(ai_work_metadata, error_message)

        raise ArgumentError, error_message
      end

      if run
        begin
          prompt = AiWorkMetadata::Lib::PromptBuilder.new(work: ai_work_metadata.work, examples: run.examples).build
        rescue AiWorkMetadata::PromptTooLong => e
          # Fail the draft rather than leave it new and its run running forever
          store_error!(ai_work_metadata, e.message)
          raise
        end
        ai_work_metadata.update!(status: :processing, prompt: prompt)
      end

      result = AiWorkMetadata::Generate.new(ai_work_metadata: ai_work_metadata).call

      if result.success?
        result.ai_work_metadata.update!(status: :finished)
      else
        store_error!(result.ai_work_metadata, result.full_errors.message)

        raise result.full_errors
      end
    ensure
      delete_finished_run_caches(run) if run
    end
  end

  private

  # The run's last draft deletes its subject heading caches rather than leaving them stored until they
  # expire. A retry of a failed draft (AiWorkMetadata::RetryFailed) creates a new cache if it needs one.
  def delete_finished_run_caches(run)
    run.reload
    return if run.subject_heading_caches.blank? || run.running?

    AiWorkMetadata::Lib::SubjectHeadingCache.delete_all(run)
  rescue StandardError => e
    Rails.logger.warn("Could not clean up subject heading caches for run #{run.id}: #{e.class}")
  end

  def store_error!(ai_work_metadata, error_message)
    ai_work_metadata.assign_error(error_message)
    ai_work_metadata.save!
  end
end
