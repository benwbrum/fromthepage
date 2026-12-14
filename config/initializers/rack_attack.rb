class Rack::Attack
  ### Configure Cache ###

  # If you don't want to use Rails.cache (Rack::Attack's default), then
  # configure it here.
  #
  # Note: The store is only used for throttling (not blocklisting and
  # safelisting). It must implement .increment and .write like
  # ActiveSupport::Cache::Store

  Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new



  # Always allow requests from localhost, so tests can run
  # (blocklist & throttles are skipped)
  if Rails.env.test?
    Rack::Attack.safelist('allow from localhost') do |req|
      # Requests are allowed if the return value is truthy
      '127.0.0.1' == req.ip || '::1' == req.ip
    end
  end

  ### Throttle Spammy Clients ###

  # If any single client IP is making tons of requests, then they're
  # probably malicious or a poorly-configured scraper. Either way, they
  # don't deserve to hog all of the app server's CPU. Cut them off!
  #
  # Note: If you're serving assets through rack, those requests may be
  # counted by rack-attack and this throttle may be activated too
  # quickly. If so, enable the condition to exclude them from tracking.

  # Throttle all requests by IP (60rpm)
  #
  # Key: "rack::attack:#{Time.now.to_i/:period}:req/ip:#{req.ip}"
  throttle('req/ip', limit: 3000, period: 5.minutes) do |req|
    req.ip # unless req.path.start_with?('/assets')
  end


  # see https://github.com/benwbrum/fromthepage/issues/4130
  Rack::Attack.blocklist('block bad bots') do |req|
    req.user_agent&.match?(/(ClaudeBot|Bytespider|SemrushBot|AhrefsBot|DataForSeoBot|AhrefsBot|DotBot|MJ12bot|PetalBot)/)
  end



  ### Prevent Brute-Force Login Attacks (SEC-07) ###

  # Sign-in is Devise's POST /users/sign_in; the form field is user[login_id] (a login or an email).
  # Many people can share one IP (classrooms, libraries), so the per-IP limit is generous and the
  # per-account limit does the real work. Devise :lockable backs both up in the database.
  # Counts live in this store (per app process), so the effective limits are higher with several
  # processes and reset on restart.
  # The routes accept a format suffix (/users/sign_in.json), so match that too.
  SIGN_IN_PATH = %r{\A/users/sign_in(\.\w+)?\z}
  # Both send an email to whatever address is posted.
  ACCOUNT_EMAIL_PATH = %r{\A/users/(password|unlock)(\.\w+)?\z}

  def self.normalized_user_param(req, key)
    user_params = req.params['user']
    return unless user_params.is_a?(Hash)

    user_params[key].to_s.downcase.gsub(/\s+/, '').presence
  end

  # Key: "rack::attack:#{Time.now.to_i/:period}:logins/ip:#{req.ip}"
  throttle('logins/ip', limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && req.path.match?(SIGN_IN_PATH)
  end

  # Throttles one account across all IPs. Anyone can use this to slow down sign-ins for a known
  # login, but only for the rest of the period.
  throttle('logins/login_id', limit: 10, period: 5.minutes) do |req|
    normalized_user_param(req, 'login_id') if req.post? && req.path.match?(SIGN_IN_PATH)
  end

  # Password reset and unlock emails: stop one client from requesting many, and stop anyone
  # flooding one inbox.
  throttle('account_emails/ip', limit: 20, period: 1.hour) do |req|
    req.ip if req.post? && req.path.match?(ACCOUNT_EMAIL_PATH)
  end

  throttle('account_emails/email', limit: 5, period: 1.hour) do |req|
    normalized_user_param(req, 'email') if req.post? && req.path.match?(ACCOUNT_EMAIL_PATH)
  end

  ### Custom Throttle Response ###

  # Tell throttled clients when they can try again.
  Rack::Attack.throttled_response_retry_after_header = true

  # By default, Rack::Attack returns an HTTP 429 for throttled responses,
  # which is just fine.
  #
  # If you want to return 503 so that the attacker might be fooled into
  # believing that they've successfully broken your app (or you just want to
  # customize the response), then uncomment these lines.
  # self.throttled_responder = lambda do |env|
  #  [ 503,  # status
  #    {},   # headers
  #    ['']] # body
  # end
end
