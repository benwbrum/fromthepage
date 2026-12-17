require 'ipaddr'
require 'net/http'
require 'open-uri'
require 'socket'

# GET requests to URLs that users (or the manifests they import) control. Refuses to connect
# to private, loopback, link-local and other non-public addresses, so an import can't reach
# internal services or the cloud metadata endpoint.
#
# The address that was checked is the address it connects to, so a DNS answer that changes
# in between can't get past the check. Each redirect is checked again.
#
# Internal servers an install does trust go in OUTBOUND_ALLOWED_HOSTS (config/settings.yml).
module SafeHttp
  class BlockedHostError < StandardError; end
  class ResponseTooLargeError < StandardError; end

  MAX_REDIRECTS = 10
  MAX_BYTES = 200.megabytes
  OPEN_TIMEOUT = 10 # seconds
  READ_TIMEOUT = 60 # seconds

  BLOCKED_RANGES = [
    '0.0.0.0/8',       # "this" network
    '10.0.0.0/8',      # private
    '100.64.0.0/10',   # carrier-grade NAT
    '127.0.0.0/8',     # loopback
    '169.254.0.0/16',  # link-local, cloud metadata
    '172.16.0.0/12',   # private
    '192.0.0.0/24',    # IETF protocol assignments
    '192.0.2.0/24',    # documentation
    '192.88.99.0/24',  # 6to4 relay
    '192.168.0.0/16',  # private
    '198.18.0.0/15',   # benchmarking
    '198.51.100.0/24', # documentation
    '203.0.113.0/24',  # documentation
    '224.0.0.0/4',     # multicast
    '240.0.0.0/4',     # reserved, broadcast
    '::/96',           # unspecified, loopback, IPv4-compatible
    '::ffff:0:0/96',   # IPv4-mapped
    '64:ff9b::/96',    # NAT64
    '64:ff9b:1::/48',  # local NAT64
    '100::/64',        # discard
    '2001::/23',       # IETF protocol assignments, Teredo
    '2001:db8::/32',   # documentation
    '2002::/16',       # 6to4
    'fc00::/7',        # unique local
    'fe80::/10',       # link-local
    'fec0::/10',       # site-local
    'ff00::/8'         # multicast
  ].map { |range| IPAddr.new(range) }.freeze

  CONNECT_ERRORS = [
    Errno::ECONNREFUSED,
    Errno::EHOSTUNREACH,
    Errno::ENETUNREACH,
    Errno::EADDRNOTAVAIL,
    Net::OpenTimeout
  ].freeze

  # Returns the body, following redirects. Raises OpenURI::HTTPError for an error status, as
  # URI#open does, so callers can keep rescuing that.
  def self.get(url, **options)
    uri = parse(url)

    (MAX_REDIRECTS + 1).times do
      response = get_response(uri, **options)

      case response
      when Net::HTTPSuccess
        return encode(response)
      when Net::HTTPRedirection
        raise http_error(response) if response['location'].blank?

        uri = parse(URI.join(uri, response['location']))
      else
        raise http_error(response)
      end
    end

    raise ArgumentError, 'Too many HTTP redirects'
  end

  # A single request. Doesn't follow redirects.
  #
  # allow_own_host: lets the request reach this app's own host, wherever it resolves to. Only
  # for page images, which can be served by the app itself.
  def self.get_response(url, headers: {}, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT, allow_own_host: false)
    uri = parse(url)
    addresses = allowed_addresses(uri, allow_own_host: allow_own_host).dup

    begin
      address = addresses.shift
      # No proxy (Net::HTTP reads http_proxy by default): a proxy looks the host up again itself,
      # so the connection wouldn't be tied to the address checked here.
      http = Net::HTTP.new(uri.hostname, uri.port, nil)
      http.ipaddr = address
      http.use_ssl = uri.is_a?(URI::HTTPS)
      http.open_timeout = open_timeout
      http.read_timeout = read_timeout
      http.start
    rescue *CONNECT_ERRORS
      retry if addresses.any?

      raise
    end

    begin
      read_response(http, Net::HTTP::Get.new(uri, headers))
    ensure
      http.finish if http.started?
    end
  end

  def self.parse(url)
    uri = url.is_a?(URI::Generic) ? url : URI.parse(url)
    raise ArgumentError, 'URL must use HTTP or HTTPS' unless uri.is_a?(URI::HTTP) && uri.hostname.present?

    uri
  end
  private_class_method :parse

  # Every address has to be public: a host that also has a private one isn't trusted
  def self.allowed_addresses(uri, allow_own_host:)
    addresses = resolve(uri.hostname)
    return addresses if trusted_host?(uri) || (allow_own_host && own_host?(uri))

    blocked = addresses.empty? || addresses.any? { |address| blocked?(address) }
    # The address is left out, since this message can be shown to the user
    raise BlockedHostError, "Requests to #{uri.hostname} are not allowed" if blocked

    addresses
  end
  private_class_method :allowed_addresses

  # The system resolver, so odd spellings (2130706433, 0x7f.1) are checked as what they'd connect to
  def self.resolve(hostname)
    Addrinfo.getaddrinfo(hostname, nil, nil, :STREAM).map(&:ip_address).uniq
  end

  def self.blocked?(address)
    ip = IPAddr.new(address.sub(/%.*\z/, ''))

    BLOCKED_RANGES.any? { |range| range.family == ip.family && range.include?(ip) }
  end

  def self.trusted_host?(uri)
    Settings.outbound_http.allowed_hosts.to_s.downcase.split(/[\s,]+/).include?(uri.hostname.downcase)
  end
  private_class_method :trusted_host?

  def self.own_host?(uri)
    host, port = Rails.application.routes.default_url_options[:host].to_s.split(':')

    uri.hostname.casecmp?(host.to_s) && (port ? uri.port == port.to_i : uri.port == uri.default_port)
  end
  private_class_method :own_host?

  def self.read_response(http, request)
    http.request(request) do |response|
      body = +''.b
      response.read_body do |chunk|
        body << chunk
        raise ResponseTooLargeError, "Response is over #{MAX_BYTES} bytes" if body.bytesize > MAX_BYTES
      end
      response.body = body
    end
  end
  private_class_method :read_response

  # Same encoding rules as URI#open
  def self.encode(response)
    charset = response.type_params['charset'] || ('utf-8' if response.main_type == 'text')
    response.body.force_encoding(charset || Encoding::BINARY)
  rescue ArgumentError # unknown charset
    response.body
  end
  private_class_method :encode

  def self.http_error(response)
    io = StringIO.new(response.body.to_s)
    OpenURI::Meta.init(io)
    io.status = [response.code, response.message]

    OpenURI::HTTPError.new("#{response.code} #{response.message}".strip, io)
  end
  private_class_method :http_error
end
