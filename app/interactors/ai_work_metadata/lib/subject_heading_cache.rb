require Rails.root.join('lib/gemini/model_support')

# Explicit Gemini context cache (cachedContents) holding a run's subject heading system instruction: the
# controlled vocabulary, collection description, local practice notes and reviewed examples, which are the
# same for every work in the run. Without it every work resends the whole vocabulary (~120k tokens for a
# large one) at the full input rate; implicit caching did not hit for this prompt in testing (#6139).
#
# One cache per run and subject heading field, recorded on run.subject_heading_caches. It is created on first
# use under a row lock on the run, so the run's parallel GenerateJobs share one cache instead of each creating
# its own. A failure never fails the draft: #name returns nil and the caller sends the system instruction
# inline. Models without explicit caching (Gemini 4) always get nil; see lib/gemini/model_support.rb.
class AiWorkMetadata::Lib::SubjectHeadingCache
  TTL = 1.hour
  # A cache this close to expiry is replaced, not reused; requests already using it finish before it expires
  RENEW_WITHIN = 10.minutes
  # After a failed creation, send inline for this long rather than retrying on every work
  RETRY_AFTER = 5.minutes
  # Gemini won't cache short content (minimum ~4k tokens); below this, send inline without trying
  MIN_CHARACTERS = 20_000

  def initialize(run:, field:, model:, system_instruction:)
    @run = run
    @field = field
    @model = model.to_s
    @system_instruction = system_instruction
  end

  # Name of a cache ("cachedContents/...") holding the system instruction, or nil to send it inline
  def name
    return unless Gemini::ModelSupport.explicit_cache?(@model)
    return if @system_instruction.to_s.length < MIN_CHARACTERS

    @run.with_lock do
      entry = @run.subject_heading_caches[field_key]
      if current?(entry)
        entry['name']
      elsif failed_recently?(entry)
        nil
      else
        create
      end
    end
  rescue StandardError => e
    log('unavailable', e)
    nil
  end

  # Forgets a cache Gemini no longer has (expired or deleted), unless another job has already replaced it.
  # Caches it replaced are kept for the run's cleanup.
  def forget(name)
    @run.with_lock do
      caches = @run.subject_heading_caches
      entry = caches[field_key]
      if entry.is_a?(Hash) && entry['name'] == name
        remaining = entry.slice('retired')
        @run.update!(subject_heading_caches: remaining.empty? ? caches.except(field_key) : caches.merge(field_key => remaining))
      end
    end
  end

  # Deletes the run's caches, including replaced ones, once it has finished; caches that already expired are
  # simply forgotten. Whether the run has finished is checked again under the lock: a draft retried since the
  # caller's check still needs the caches, and #name waits for this lock before handing a cache out.
  def self.delete_all(run)
    run.with_lock do
      unless run.running?
        run.subject_heading_caches.each_value do |entry|
          cache_names(entry).each { |name, model| delete(run, name, model) }
        end
        run.update!(subject_heading_caches: nil)
      end
    end
  end

  # [name, model] pairs for an entry's current cache and the caches it replaced
  def self.cache_names(entry)
    return [] unless entry.is_a?(Hash)

    [*Array(entry['retired']), entry].filter_map do |cache|
      [cache['name'], cache['model']] if cache.is_a?(Hash) && cache['name'].present?
    end
  end

  def self.delete(run, name, model)
    AiWorkMetadata::Lib::Gemini::GenerateHandler.client_for(model).request(name, nil, request_method: 'DELETE')
  rescue StandardError => e
    Rails.logger.warn("Could not delete subject heading cache for run #{run.id}: #{sanitize(e)}")
  end

  def self.sanitize(error)
    AiTranscription::Lib::ErrorMessageSanitizer.sanitize(error.message)
  end

  private

  def field_key
    @field.id.to_s
  end

  def digest
    @digest ||= Digest::SHA256.hexdigest(@system_instruction)
  end

  def matches?(entry)
    entry.is_a?(Hash) && entry['model'] == @model && entry['digest'] == digest
  end

  def current?(entry)
    matches?(entry) && entry['name'].present? && Time.iso8601(entry['expires_at'].to_s) > RENEW_WITHIN.from_now
  rescue ArgumentError
    false
  end

  def failed_recently?(entry)
    matches?(entry) && entry['name'].blank? && Time.iso8601(entry['failed_at'].to_s) > RETRY_AFTER.ago
  rescue ArgumentError
    false
  end

  # Runs inside the row lock, so it records a failure instead of raising (which would roll back the lock's
  # transaction and leave other jobs to retry the creation)
  def create
    response = AiWorkMetadata::Lib::Gemini::GenerateHandler.client_for(@model).request('cachedContents', {
      model: "models/#{@model}",
      displayName: "fromthepage run #{@run.id} field #{@field.id}",
      systemInstruction: { parts: [{ text: @system_instruction }] },
      ttl: "#{TTL.to_i}s"
    })
    name = response['name'].presence or raise 'Gemini did not return a cache name'

    record('name' => name, 'expires_at' => expires_at(response['expireTime']))
    name
  rescue StandardError => e
    log('could not be created', e)
    record('failed_at' => Time.current.iso8601)
    nil
  end

  # A cache being replaced (near expiry, or its instruction changed) may still be serving requests, so it isn't
  # deleted here; it's kept under 'retired' and deleted with the run's other caches
  def record(attributes)
    entry = { 'model' => @model, 'digest' => digest }.merge(attributes)
    retired = self.class.cache_names(@run.subject_heading_caches[field_key]).map { |name, model| { 'name' => name, 'model' => model } }
    entry['retired'] = retired if retired.any?
    @run.update!(subject_heading_caches: @run.subject_heading_caches.merge(field_key => entry))
  end

  def expires_at(expire_time)
    Time.iso8601(expire_time.to_s).iso8601
  rescue ArgumentError
    TTL.from_now.iso8601
  end

  def log(problem, error)
    Rails.logger.warn("Subject heading cache for run #{@run.id} field #{@field.id} #{problem}: #{self.class.sanitize(error)}")
  end
end
