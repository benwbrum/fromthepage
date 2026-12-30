class AiWorkMetadata::Generate < ApplicationInteractor
  attr_accessor :ai_work_metadata

  # Main business logic for AI Work Metadata generation is contained here.
  # AiWorkMetadata params (model, prompt, etc) passed at this point are EXPECTED to be sanitized and validated.
  #
  # All AI Work Metadata generation calls must go through AiWorkMetadata::GenerateJob
  #
  # @params ai_work_metadata: required
  #   - Valid ai_work_metadata record to be used for generation
  def initialize(ai_work_metadata:)
    @ai_work_metadata = ai_work_metadata
    @work = @ai_work_metadata.work
    @collection = @work.collection

    super
  end

  def perform
    AiWorkMetadata.validate_generation_model!(@ai_work_metadata.model)

    subject_fields = subject_heading_fields
    if metadata_fields_to_generate?
      response_text, reasoning, metadata, _response = generate_handler.perform

      handle_response(response_text, reasoning, metadata)
    end

    generate_subject_headings(subject_fields) if subject_fields.any?
  ensure
    # Also for failed drafts, whose usage was saved before validation failed
    record_cached_token_count
  end

  private

  def metadata_fields_to_generate?
    draft_fields.any? { |field| AiWorkMetadata::Lib::ResponseValidator::SKIP_TYPES.exclude?(field.input_type) }
  end

  # Subject headings come from a field's authority list, which is too large for the regular metadata prompt,
  # so each subject heading field gets its own request. Candidates are keyed by field id, like metadata_json.
  def subject_heading_fields
    fields = @collection.metadata_fields.includes(:subject_heading_inventory)
    if (configuration = @ai_work_metadata.generation_configuration)
      configured = configuration.fetch('fields').select { |field| field['input_type'] == 'subject_headings' }
      return [] if configured.empty?

      current = AiWorkMetadata::Lib::Configuration.capture(@collection).fetch('fields').index_by { |field| field['id'] }
      unless configured.all? { |field| current[field['id']] == field }
        raise ArgumentError, 'Subject heading settings changed. Regenerate the draft with the current settings.'
      end

      fields = fields.where(id: configured.map { |field| field['id'] })
    end

    fields.select { |field| field.subject_headings? && field.subject_heading_inventory.present? }
  end

  def draft_fields
    @draft_fields ||= @ai_work_metadata.draft_fields.to_a
  end

  def generate_subject_headings(fields)
    candidates = {}
    reasoning = {}
    usage = {}

    fields.each do |field|
      field_candidates, field_reasoning, field_usage =
        AiWorkMetadata::Lib::SubjectHeadingGenerator.new(work: @work, field: field, examples: examples,
                                                         run: @ai_work_metadata.ai_work_metadata_run).perform
      candidates[field.id.to_s] = field_candidates
      reasoning[field.id.to_s] = field_reasoning if field_reasoning.present?
      usage[field.id.to_s] = field_usage
    end

    metadata = @ai_work_metadata.metadata.is_a?(Hash) ? @ai_work_metadata.metadata.dup : {}
    metadata['subject_headings'] = usage
    metadata['total_token_count'] = metadata['total_token_count'].to_i + usage.values.sum { |u| u[:total_token_count].to_i }

    @ai_work_metadata.update!(
      subject_heading_candidates: candidates,
      reasoning: [@ai_work_metadata.reasoning, *reasoning.values].compact_blank.join("\n\n").presence,
      metadata: metadata
    )
  end

  # Input tokens served from a context cache (billed at the reduced rate), across the main and subject heading
  # calls, for the draft pages to show
  def record_cached_token_count
    metadata = @ai_work_metadata.metadata
    return unless metadata.is_a?(Hash)

    subject_heading_usage = metadata['subject_headings'].is_a?(Hash) ? metadata['subject_headings'].values : []
    count = metadata['cached_content_token_count'].to_i +
            subject_heading_usage.sum { |usage| usage.to_h.stringify_keys['cached_content_token_count'].to_i }
    return unless count.positive?

    @ai_work_metadata.update!(metadata: metadata.merge('cached_token_count' => count))
  end

  def examples
    @ai_work_metadata.ai_work_metadata_run&.examples || []
  end

  def handle_response(response_text, reasoning, metadata)
    validator = AiWorkMetadata::Lib::ResponseValidator.new(
      fields: draft_fields,
      response_text: response_text
    )

    if validator.valid?
      values = validator.parsed_json
      suggested_title = values.delete(AiWorkMetadata::SUGGESTED_TITLE_KEY)
      @ai_work_metadata.update!(
        metadata_json: values,
        reasoning: reasoning,
        metadata: with_suggested_title(metadata, suggested_title)
      )
    else
      @ai_work_metadata.update!(
        reasoning: reasoning,
        metadata: metadata
      )
      raise ArgumentError, "AI work metadata JSON validation failed: #{validator.errors.join('; ')}"
    end
  end

  # A split draft's title suggestion, kept with the call's details rather than as a field value (#6161)
  def with_suggested_title(metadata, suggestion)
    return metadata unless @ai_work_metadata.ai_work_metadata_run&.split? && suggestion.is_a?(String)

    title = suggestion.squish.truncate(Work.columns_hash['title'].limit)
    return metadata if title.blank? || title == @work.title

    (metadata.is_a?(Hash) ? metadata : {}).merge(AiWorkMetadata::SUGGESTED_TITLE_KEY => title)
  end

  def generate_handler
    @generate_handler ||= AiWorkMetadata::Lib::Gemini::GenerateHandler.new(
      model: @ai_work_metadata.model,
      prompt: @ai_work_metadata.prompt
    )
  end
end
