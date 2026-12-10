class SessionTimeoutFailure < Devise::FailureApp
  LAST_PAGE_ENV = 'fromthepage.page_before_logout'.freeze

  def respond
    if warden_message == :timeout
      SessionResume.store(request.session, request.env[LAST_PAGE_ENV])
      return http_auth if request.get? && !SessionResume.browser_page?(request)
    end

    super
  end

  protected

  def redirect_url
    warden_message == :timeout ? scope_url : super
  end

  def store_location!
    super unless warden_message == :timeout
  end
end
