class AiWorkMetadata::Lib::PromptBuilder
  SKIP_TYPES = %w[instruction].freeze

  # @params reviewed_title: the title the owner gave the work while splitting it. The draft takes it as context
  #   and returns a suggested title separately, which the owner may use instead.
  def initialize(work:, examples: [], configuration: nil, reviewed_title: nil)
    @work = work
    @examples = examples
    @reviewed_title = reviewed_title.presence
    collection = work.collection
    @description_instructions = configuration ? configuration.fetch('instructions') : collection.description_instructions
    ordered_fields = if configuration
      AiWorkMetadata::Lib::Configuration.fields(configuration)
    else
      collection.metadata_fields.order(:line_number, :position)
    end
    @prompt_fields = ordered_fields.reject { |field| field.input_type == 'subject_headings' }
    @fields = @prompt_fields.reject { |field| SKIP_TYPES.include?(field.input_type) }
  end

  # Raises AiWorkMetadata::PromptTooLong when the prompt won't fit in the prompt column
  def build
    prompt = text
    if prompt.bytesize > AiWorkMetadata::MAX_PROMPT_BYTES
      raise AiWorkMetadata::PromptTooLong,
            "The work's text is too long for an AI metadata draft (#{prompt.bytesize.fdiv(1.megabyte).round(1)} MB; " \
            "the limit is #{AiWorkMetadata::MAX_PROMPT_BYTES.fdiv(1.megabyte).round} MB)"
    end

    prompt
  end

  private

  def text
    <<~PROMPT
      You are cataloging a historical document based on its transcribed text.
      Extract descriptive metadata about the document and return your results as a valid JSON object.
      Use the numeric field ID shown before each field name as the JSON key (as a string).
      #{instructions}#{reviewed_title}
      Fields to extract:
      #{field_list}

      Rules:
      - Return ONLY a valid JSON object. Do not include any text, explanation, or markdown outside the JSON.
      - Use the numeric field ID as each key (as a string).
      - Lines beginning with "Instruction:" are guidance for the fields that follow, not fields to include in the JSON.
      - If a field cannot be determined from the text, use null as the value.
      - For select fields, use one of the listed options exactly as shown, or null if none apply.
      - For multiselect fields, return an array of one or more of the listed options, or an empty array if none apply.
      #{suggested_title_rule}

      Expected JSON format:
      #{example_json}
      #{reviewed_examples}
      #{document_text_label}
      #{@work.plaintext_for_ai}
    PROMPT
  end

  # Owner-reviewed documents from this collection, so drafts follow the collection's cataloging conventions
  def reviewed_examples
    examples = @examples.filter_map do |example|
      json = example.metadata_json(@fields)
      next if json.values.all?(&:nil?)

      "Example document: #{example.title}\nText:\n#{example.text}\nMetadata:\n#{JSON.pretty_generate(json)}"
    end
    return '' if examples.empty?

    "\nThe project owner reviewed and corrected the metadata for these documents from the same collection. " \
      "Follow their conventions (wording, level of detail, date and name formats) for the document below.\n\n" \
      "#{examples.join("\n\n")}\n"
  end

  def document_text_label
    return 'Document text:' unless @work.machine_plaintext_for_ai?

    'Document text (some or all of it is machine transcription and may contain errors):'
  end

  def instructions
    return '' if @description_instructions.blank?

    "\nAdditional instructions from the project owner:\n#{@description_instructions}\n"
  end

  def field_list
    @prompt_fields.map { |field| format_prompt_field(field) }.join("\n")
  end

  def format_prompt_field(field)
    return "- Instruction: #{field.label}" if field.input_type == 'instruction'

    format_field(field)
  end

  def format_field(field)
    desc = "- #{field.id} \"#{field.label}\" (#{field.input_type})"
    if %w[select multiselect].include?(field.input_type)
      opts = TranscriptionField.option_list(field.options, field.input_type)
      desc += ", options: #{JSON.generate(opts)}" if opts.any?
    end
    desc
  end

  def reviewed_title
    return '' unless @reviewed_title

    "\nThe project owner titled this document \"#{@reviewed_title}\" while separating it from a larger digitized " \
      "folder. Use that title as context.\n"
  end

  def suggested_title_rule
    return '' unless @reviewed_title

    "- Also return the key \"#{AiWorkMetadata::SUGGESTED_TITLE_KEY}\": a better title in the same style as the owner's, if the text " \
      'shows that their title is wrong or incomplete; otherwise null.'
  end

  def example_json
    example = @fields.each_with_object({}) { |f, h| h[f.id.to_s] = example_value(f) }
    example[AiWorkMetadata::SUGGESTED_TITLE_KEY] = nil if @reviewed_title
    JSON.pretty_generate(example)
  end

  def example_value(field)
    case field.input_type
    when 'date' then 'YYYY-MM-DD'
    when 'select'
      opts = TranscriptionField.option_list(field.options, field.input_type)
      opts.first || 'option_value'
    when 'multiselect'
      opts = TranscriptionField.option_list(field.options, field.input_type)
      opts.first(1).presence || ['option_value']
    else
      'extracted text'
    end
  end
end
