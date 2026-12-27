# Asks the model for subject headings for one work and one subject heading field.
# Returns [candidates, reasoning, usage]: candidates are SubjectHeading snapshots ({'heading', 'uri'}).
#
# Drafts that belong to a run share an explicit context cache of the system instruction (the vocabulary),
# see AiWorkMetadata::Lib::SubjectHeadingCache. Drafts outside a run, and models without explicit caching,
# send the system instruction inline.
class AiWorkMetadata::Lib::SubjectHeadingGenerator
  def initialize(work:, field:, model: AiWorkMetadata::SUBJECT_HEADING_MODEL, examples: [], run: nil)
    @work = work
    @field = field
    @model = model
    @examples = examples
    @run = run
  end

  def perform
    response_text, reasoning, usage, _response = request_headings

    parser = AiWorkMetadata::Lib::SubjectHeadingResponseParser.new(response_text: response_text, prompt_builder: prompt_builder)
    candidates = parser.candidates
    raise ArgumentError, 'AI subject heading response could not be parsed' if parser.malformed? && candidates.empty?

    usage = usage.merge(model: @model, explicit_cache: @cache_used || nil, invalid_ids: parser.invalid_ids.presence,
                        malformed_json: parser.malformed? || nil).compact
    [candidates, reasoning, usage]
  end

  private

  # Uses the run's cache when there is one. If Gemini no longer has it (expired or deleted), the cache is
  # forgotten and the request is sent once more with a new cache, or inline if none can be created.
  def request_headings
    cache_name = cache&.name
    send_request(cache_name)
  rescue StandardError => e
    raise unless cache_name && AiWorkMetadata::Lib::Gemini::GenerateHandler.cache_missing_error?(e)

    cache.forget(cache_name)
    send_request(cache.name)
  end

  def send_request(cache_name)
    result = handler(cache_name).perform
    @cache_used = cache_name.present?
    result
  end

  def cache
    return unless @run

    @cache ||= AiWorkMetadata::Lib::SubjectHeadingCache.new(
      run: @run, field: @field, model: @model, system_instruction: prompt_builder.system_instruction
    )
  end

  def prompt_builder
    @prompt_builder ||= AiWorkMetadata::Lib::SubjectHeadingPromptBuilder.new(work: @work, field: @field, examples: @examples)
  end

  def handler(cache_name)
    AiWorkMetadata::Lib::Gemini::GenerateHandler.new(
      model: @model,
      system_instruction: prompt_builder.system_instruction,
      prompt: prompt_builder.user_prompt,
      json_response: true,
      cached_content: cache_name
    )
  end
end
