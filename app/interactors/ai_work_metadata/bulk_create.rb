class AiWorkMetadata::BulkCreate < ApplicationInteractor
  BATCH_SIZE = 1_000
  include AiWorkMetadata::Lib::Common

  # @params run: optional AiWorkMetadataRun the drafts belong to. Run drafts start as `new` (not started);
  #   AiWorkMetadata::GenerateJob moves them to `processing` when it picks them up.
  def initialize(collection:, user:, scope: nil, model: nil, run: nil)
    @collection = collection
    @user = user
    @scope = scope
    @model = model
    @run = run
    @initial_status = run ? :new : :processing

    super
  end

  def perform
    check_user_permission

    raise ArgumentError, 'Collection has no metadata fields configured' unless @collection.metadata_fields.exists?

    @sanitized_model = sanitize_model

    # Serialize setup with work-level generation so both paths see queued attempts.
    @collection.with_lock { prepare_drafts }
  end

  private

  def prepare_drafts
    ai_work_metadata_records = []

    works.find_each do |work|
      @work = work
      existing = latest_ai_work_metadata_for_model_engine(work)
      next if existing&.status_processing? || (existing&.status_new? && (existing.ai_work_metadata_run_id || existing.generation_configuration))

      sanitized_prompt, error_message = prompt_or_error
      new_run_draft = @run && existing && existing.ai_work_metadata_run_id != @run.id &&
                      (existing.status_finished? || existing.generation_configuration)
      if existing.nil? || new_run_draft
        draft = AiWorkMetadata.new(
          work_id: work.id,
          model: @sanitized_model,
          prompt: sanitized_prompt,
          status: @initial_status,
          ai_work_metadata_run_id: @run&.id
        )
        ai_work_metadata_records << with_error(draft, error_message)
      elsif existing.regenerable? && existing.generation_configuration.nil?
        existing.status = @initial_status
        existing.model = @sanitized_model
        existing.prompt = sanitized_prompt
        existing.ai_work_metadata_run_id = @run.id if @run
        existing.reviewed_at = nil if @run && existing.ai_work_metadata_run_id_changed?
        ai_work_metadata_records << with_error(existing, error_message)
      end
    end

    AiWorkMetadata.import! ai_work_metadata_records,
                           on_duplicate_key_update: [:status, :model, :prompt, :ai_work_metadata_run_id, :reviewed_at, :metadata],
                           batch_size: BATCH_SIZE
  end

  # A work whose prompt can't be built (its text is too long, say) gets a failed draft
  # instead of failing the whole import
  def prompt_or_error
    [build_prompt, nil]
  rescue StandardError => e
    [nil, e.message]
  end

  def with_error(draft, error_message)
    return draft unless error_message

    metadata = draft.metadata.is_a?(Hash) ? draft.metadata.dup : {}
    metadata['error_message'] = AiTranscription::Lib::ErrorMessageSanitizer.sanitize(error_message)
    draft.status = :error
    draft.metadata = metadata
    draft
  end

  def works
    return @works if defined?(@works)

    @works = @collection.works.includes(:ai_work_metadata)

    return @works if @scope.nil?

    work_ids = @scope[:work_ids] || []

    @works = @works.where(id: work_ids)

    @works
  end

  def latest_ai_work_metadata_for_model_engine(work)
    engine = AiWorkMetadata.engine_for_model(@sanitized_model)

    work.ai_work_metadata
        .sort_by(&:created_at)
        .reverse
        .detect { |ai_work_metadata| ai_work_metadata.engine == engine }
  end
end
