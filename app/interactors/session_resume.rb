class SessionResume
  LAST_PAGE = :last_authenticated_page
  RETURN_TO = :resume_after_sign_in
  EXPIRES_IN = 30.minutes
  NAVIGATION_PARAMS = %w[page page_range needs_review locale page_id work_id collection_id document_set_id].freeze

  def self.remember(request, response, user)
    return unless user && !user.guest? && browser_page?(request)
    return unless response.successful? && response.media_type == 'text/html'

    query = request.query_parameters.slice(*NAVIGATION_PARAMS).select { |_, value| value.is_a?(String) }
    path = [request.path, query.to_query.presence].compact.join('?')
    return unless local_path?(path)

    request.session[LAST_PAGE] = { 'user_id' => user.id, 'path' => path }
  end

  def self.store(session, destination)
    return unless destination && local_path?(destination['path'])

    session.delete(:user_return_to)
    session[RETURN_TO] = destination.merge('expires_at' => EXPIRES_IN.from_now.to_i)
  end

  def self.pending_page?(request)
    destination = request.session[RETURN_TO]
    current?(destination) && browser_page?(request) && destination['path'].split('?', 2).first == request.path
  end

  def self.take(session, user)
    destination = session.delete(RETURN_TO)
    return unless current?(destination) && destination['user_id'] == user.id

    destination['path']
  end

  def self.browser_page?(request)
    request.get? && request.format == Mime[:html] && !request.xhr? &&
      request.headers['Turbo-Frame'].blank? && request.headers['Sec-Fetch-Dest'].in?([nil, 'document'])
  end

  def self.current?(destination)
    destination && destination['expires_at'] > Time.current.to_i
  end

  def self.local_path?(path)
    return false unless path.is_a?(String) && path.bytesize <= 512

    decoded = URI::DEFAULT_PARSER.unescape(path.split('?', 2).first.to_s).b
    decoded.start_with?('/') && !decoded.start_with?('//') && !decoded.match?(/[\\[:cntrl:]]/)
  end

  private_class_method :current?, :local_path?
end
