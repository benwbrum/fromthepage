require Rails.root.join('lib/gemini/model_support')

# One Gemini call for one window of a work: the page transcripts as text parts, JSON out.
class Segmentation::Lib::Gemini::SegmentHandler
  # Raised when Gemini stops before finishing its answer (finishReason other than STOP), e.g. MAX_TOKENS when
  # thinking uses up the output budget; the answer is then incomplete even if it parses
  class IncompleteResponse < StandardError
    attr_reader :usage, :answer

    def initialize(message, usage: {}, answer: nil)
      super(message)
      @usage = usage
      @answer = answer
    end
  end

  MAX_RETRY = 4
  RETRY_STATUSES = [429, 500, 502, 503, 504].freeze
  # A 600-page window takes 1–5 minutes; Net::HTTP's default read timeout is 60 seconds
  TIMEOUT = 15.minutes.to_i

  # @params parts: required - Gemini content parts ([{ text: }, ...])
  # @params model: required
  # @params thinking_level: optional - "low", "medium" or "high"
  def initialize(parts:, model:, thinking_level: nil)
    @parts = parts
    @model = model
    @thinking_level = thinking_level
  end

  # Returns [answer_text, usage]; usage includes the token counts and finish reason
  def perform
    attempt = 0
    begin
      attempt += 1
      response = client.generate_content(payload)
    rescue StandardError => e
      status = self.class.http_status(e)
      raise unless RETRY_STATUSES.include?(status) && attempt <= MAX_RETRY

      delay = 5 * (2**attempt)
      Rails.logger.warn("Gemini segmentation HTTP #{status} (attempt #{attempt}/#{MAX_RETRY}); retrying in #{delay}s")
      sleep(delay)
      retry
    end

    usage = extract_usage(response)
    answer = extract_answer(response)
    unless usage[:finish_reason] == 'STOP'
      raise IncompleteResponse.new("Gemini stopped early (#{usage[:finish_reason] || 'no finish reason'})", usage: usage, answer: answer)
    end

    [answer, usage]
  end

  # The HTTP status behind a gemini-ai or Faraday error, if any. gemini-ai wraps Faraday's 5xx errors in a
  # RequestError whose request is the Faraday error; 4xx errors arrive as Faraday errors
  def self.http_status(error)
    faraday_error = error.respond_to?(:request) ? error.request : error
    response = faraday_error.response if faraday_error.respond_to?(:response)
    status = response[:status] if response.is_a?(Hash)
    status || error.message.to_s[/\b(429|5\d\d)\b/, 1]&.to_i
  end

  private

  def client
    @client ||= ::Gemini.new(
      credentials: {
        service: 'generative-language-api',
        api_key: ENV.fetch('GEMINI_API_KEY') { raise ArgumentError, 'GEMINI_API_KEY environment variable is not set' },
        version: ::Gemini::ModelSupport::VERSION_MAP[@model] || 'v1'
      },
      options: { model: @model, connection: { request: { timeout: TIMEOUT } } }
    )
  end

  def payload
    thinking = { include_thoughts: true }
    thinking[:thinking_level] = @thinking_level if @thinking_level.present?
    generation_config = { response_mime_type: 'application/json' }
    generation_config[:thinking_config] = thinking if ::Gemini::ModelSupport::REASONING_MAP[@model]

    { contents: [{ role: 'user', parts: @parts }], generation_config: generation_config }
  end

  def extract_answer(response)
    parts = response.dig('candidates', 0, 'content', 'parts') || []
    parts.reject { |part| ActiveRecord::Type::Boolean.new.cast(part['thought']) }.filter_map { |part| part['text'] }.join.strip
  end

  def extract_usage(response)
    usage = response['usageMetadata'] || {}
    {
      prompt_token_count: usage['promptTokenCount'],
      candidates_token_count: usage['candidatesTokenCount'],
      thoughts_token_count: usage['thoughtsTokenCount'],
      cached_content_token_count: usage['cachedContentTokenCount'],
      total_token_count: usage['totalTokenCount'],
      finish_reason: response.dig('candidates', 0, 'finishReason')
    }.compact
  end
end
