require 'net/http'
require 'digest'
require 'time'

class SubjectHeadings::AuthorityLookup
  class LookupError < StandardError; end
  class TransientError < LookupError
    attr_reader :retry_after, :status

    def initialize(message, retry_after: nil, status: nil)
      super(message)
      @retry_after, @status = retry_after, status
    end
  end
  MAX_COMPONENTS = 8
  SOURCES = %w[subjects names genreForms].freeze

  # LC's Suggest2 contract: hits[].aLabel, suggestLabel, uri.
  # See doc/subject_headings.md for documentation and primary client references.
  def initialize(cache: Rails.cache, sleeper: ->(seconds) { sleep seconds }, logger: Rails.logger, heartbeat: nil)
    @cache, @sleeper, @logger, @heartbeat = cache, sleeper, logger, heartbeat
  end

  TYPES = { 'subjects' => 'Subject', 'names' => 'Name', 'genreForms' => 'Genre/form' }.freeze
  MADS = 'http://www.loc.gov/mads/rdf/v1#'.freeze

  def self.normalize(label)
    label.to_s.gsub(/[[:space:]]+/, ' ').strip.gsub(/ ?(?:--|—) ?/, '--')
      .sub(/\.\z/, '').gsub(/(?<=[[:alpha:]][[:alpha:]])\.(?=[[:alpha:]])/, '. ')
  end

  def call(heading, identifier: nil)
    key = Digest::SHA256.hexdigest([heading, identifier].to_json)
    fetched = false
    normalized = self.class.normalize(heading)
    parts = normalized.split('--', -1)
    subdivided = parts.size > 1 && parts.none?(&:blank?)
    version = subdivided ? 'v4' : 'v2'
    result = @cache.fetch("subject-headings/loc/#{version}/#{key}", expires_in: 7.days) do
      fetched = true
      supplied = authority(identifier) if authority_uri(identifier)
      if supplied && equivalent?(heading, supplied)
        next [supplied]
      end
      supplied = supplied.merge('identifier_mismatch' => true) if supplied
      candidates = search(heading, 'leftanchored')
      verified = verify_candidates(heading, candidates)
      next (verified + [supplied]).compact if verified.any? { |hit| hit['aLabel'] == heading }
      if normalized != heading
        candidates += search(normalized, 'leftanchored')
        verified += verify_candidates(heading, candidates)
      end
      if verified.any? { |hit| self.class.normalize(hit['aLabel']) == normalized }
        next (verified + [supplied]).compact.uniq { |hit| hit['uri'] }
      end
      verified += candidates.map { |hit| authority(hit['uri']) }
      next (verified + [supplied]).compact.uniq { |hit| hit['uri'] } if verified.any? { |hit| equivalent?(heading, hit) }
      if subdivided
        # Spaces help discover candidates. Only the original subdivision boundaries
        # count when comparing the returned authority with the uploaded heading.
        query = parts.join(' ')
        spaced = search(query, 'leftanchored', sources: ['subjects'])
        verified += verify_candidates(heading, spaced, alternate: query)
        next (verified + [supplied]).compact.uniq { |hit| hit['uri'] } if verified.any? { |hit| equivalent?(heading, hit) }
        candidates += spaced
      end
      keywords = search(heading, 'keyword')
      verified += verify_candidates(heading, keywords)
      candidates += keywords
      hits = (verified + [supplied].compact + candidates.map { |hit| hit.merge('evidence' => 'keyword') }).uniq { |hit| hit['uri'] }
      if subdivided && parts.size <= MAX_COMPONENTS && verified.none? { |hit| equivalent?(heading, hit) }
        hits.concat(component_evidence(parts))
      end
      hits
    end
    @logger.info("LC_AUTHORITY lookup_finished #{ { heading: heading, cache_hit: !fetched, candidates: result.size }.to_json}")
    result
  end

  private

  def equivalent?(heading, hit)
    match_type(heading, hit).present?
  end

  def match_type(heading, hit)
    return 'exact' if hit['aLabel'] == heading

    normalized = self.class.normalize(heading)
    return 'formatting' if self.class.normalize(hit['aLabel']) == normalized
    'variant' if hit.fetch('variants', []).any? { |label| self.class.normalize(label) == normalized }
  end

  def authority_uri(value)
    match = value.to_s.match(%r{\Ahttps?://id\.loc\.gov/authorities/(subjects|names|genreForms)/([A-Za-z0-9_-]+)(?:\.html)?/?(?:\#.*)?\z})
    "https://id.loc.gov/authorities/#{match[1]}/#{match[2]}" if match
  end

  def authority(value)
    canonical = authority_uri(value)
    raise LookupError, 'Unsupported LC authority identifier' unless canonical
    @cache.fetch("subject-headings/record/v2/#{Digest::SHA256.hexdigest(canonical)}", expires_in: 7.days) do
      data = request_json(URI("#{canonical}.madsrdf_raw.jsonld"), 'authority')
      graph = data.is_a?(Hash) ? data['@graph'] : data
      raise LookupError, 'Authority response could not be processed.' unless graph.is_a?(Array) && graph.all? { |node| node.is_a?(Hash) }
      root = graph.find { |node| authority_uri(node['@id']) == canonical }
      # Records such as names/n79027034 (Alabama) also carry language-tagged
      # vernacular forms of the authorized label (앨라배마, Алабама, ...). The
      # untagged value is the authorized heading; the others count as variants.
      labels = Array(root && root["#{MADS}authoritativeLabel"]).select { |label| label.is_a?(Hash) && label['@value'].is_a?(String) }
      primary, vernacular = labels.partition { |label| label['@language'].blank? }
      primary = labels if primary.empty? && labels.one?
      raise LookupError, 'Authority response could not be processed.' unless primary.one?
      variants = vernacular.map { |label| label['@value'] } - [primary.first['@value']]
      variants += Array(root["#{MADS}hasVariant"]).flat_map do |link|
        node = graph.find { |entry| entry['@id'] == link['@id'] } if link.is_a?(Hash)
        values(node, 'variantLabel')
      end
      { 'aLabel' => primary.first['@value'], 'uri' => canonical, 'variants' => variants,
        'authority_type' => TYPES.fetch(canonical.split('/')[4]), 'evidence' => 'authority' }
    end
  end

  def values(node, predicate)
    Array(node && node["#{MADS}#{predicate}"]).filter_map { |value| value['@value'] if value.is_a?(Hash) }
  end

  # A constructed string may appear in the catalog without a standalone URI.
  # Reuse checks for common places and form subdivisions across an entire file.
  def component_evidence(parts)
    main = component_matches(parts.first)
    return [] if main.empty?

    components = [{ 'label' => parts.first, 'matches' => main }]
    parts.drop(1).each do |part|
      components << { 'label' => part, 'matches' => component_matches(part) }
    end
    [{ 'evidence' => 'components', 'parts' => components }]
  end

  def component_matches(part)
    key = Digest::SHA256.hexdigest(part)
    @cache.fetch("subject-headings/component/v2/#{key}", expires_in: 7.days) do
      candidates = search(part, 'leftanchored')
      verify_candidates(part, candidates).filter_map do |hit|
        type = match_type(part, hit)
        hit.slice('aLabel', 'authority_type', 'uri').merge('match_type' => type) if type
      end
    end
  end

  def search(heading, searchtype, sources: SOURCES)
    sources.flat_map do |source|
      uri = URI("https://id.loc.gov/authorities/#{source}/suggest2/")
      uri.query = URI.encode_www_form(q: heading, count: 20, searchtype: searchtype)
      data = request_json(uri, source)
      unless data.is_a?(Hash) && data['hits'].is_a?(Array) && data['count'].is_a?(Numeric)
        raise LookupError, 'Authority response could not be processed.'
      end
      data['hits'].map do |hit|
        raise LookupError, 'Authority response could not be processed.' unless hit.is_a?(Hash) && authority_uri(hit['uri'])
        hit.slice('aLabel', 'suggestLabel').merge('uri' => authority_uri(hit['uri']))
      end
    end.uniq { |hit| hit['uri'] }
  end

  def verify_candidates(heading, hits, alternate: nil)
    labels = [self.class.normalize(heading), alternate].compact
    hits.select do |hit|
      !hit['aLabel'].is_a?(String) || labels.include?(self.class.normalize(hit['aLabel'])) ||
        labels.include?(self.class.normalize(hit['suggestLabel']))
    end.map { |hit| authority(hit['uri']) }
  end

  def request_json(uri, source)
    attempts = 0
    begin
      attempts += 1
      @heartbeat&.call
      @sleeper.call(0.25) # sequential, at most four uncached requests/second
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 10
      http.write_timeout = 5
      http.max_retries = 0
      @logger.info("LC_AUTHORITY request #{ { url: uri.to_s, attempt: attempts }.to_json}")
      response = http.get(uri.request_uri, 'Accept' => 'application/json', 'User-Agent' => 'FromThePage-SubjectHeadings/1.0')
      @logger.info("LC_AUTHORITY response #{ { source: source, status: response.code, retry_after: response['Retry-After'], content_type: response['Content-Type'] }.to_json}")
      @logger.debug { "LC_AUTHORITY response body #{response.body.to_s.byteslice(0, 4096).to_s.force_encoding(Encoding::UTF_8).scrub.to_json}" }
      if response.code == '429' || response.code.to_i >= 500
        raise TransientError.new("LC returned HTTP #{response.code}", retry_after: retry_after_seconds(response['Retry-After']), status: response.code)
      end
      raise LookupError, "LC returned HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      JSON.parse(response.body)
    rescue TransientError, Timeout::Error, IOError, SocketError, SystemCallError => e
      if attempts < 3
        base = e.is_a?(TransientError) && %w[429 503].include?(e.status) ? 30 : 2
        delay = [base * (2**(attempts - 1)), e.is_a?(TransientError) ? e.retry_after.to_f : 0].max
        @logger.warn("LC_AUTHORITY retry #{ { source: source, attempt: attempts, error: e.message, delay_seconds: delay }.to_json}")
        wait(delay)
        retry
      end
      @logger.error("LC_AUTHORITY failed #{ { source: source, attempts: attempts, error_class: e.class.name, error: e.message }.to_json}")
      raise LookupError, "LC #{source} request failed after #{attempts} attempts: #{e.message} (#{e.class.name.demodulize})"
    rescue JSON::ParserError, OpenSSL::SSL::SSLError => e
      @logger.error("LC_AUTHORITY failed #{ { source: source, error_class: e.class.name }.to_json}")
      raise LookupError, 'Authority response could not be processed.' if e.is_a?(JSON::ParserError)
      raise LookupError, "LC #{source} request failed (#{e.class.name.demodulize})"
    end
  end

  def retry_after_seconds(value)
    return nil if value.blank?
    return value.to_i if value.match?(/\A\d+\z/)
    [Time.httpdate(value) - Time.now, 0].max
  rescue ArgumentError
    nil
  end

  def wait(seconds)
    @logger.info("LC_AUTHORITY wait_started #{ { delay_seconds: seconds, resume_at: (Time.now + seconds).utc.iso8601 }.to_json}")
    return @sleeper.call(seconds) unless @heartbeat
    while seconds.positive?
      @heartbeat.call
      interval = [seconds, 30].min
      @sleeper.call(interval)
      seconds -= interval
      @logger.info("LC_AUTHORITY wait_progress #{ { remaining_seconds: seconds }.to_json}")
    end
    @heartbeat.call
    @logger.info('LC_AUTHORITY wait_finished')
  end
end
