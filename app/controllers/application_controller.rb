class ApplicationController < ActionController::Base
  include CookiesConsent
  include NewRelicRequestAttributes
  include Permissions

  DEFAULT_PER_PAGE = 200

  protect_from_forgery with: :exception, except: [:switch_locale, :saml]

  before_action do
    next unless current_user&.admin

    Rack::MiniProfiler.authorize_request
  end

  before_action :redirect_to_sign_in_for_timed_out_page, unless: :devise_controller?
  before_action :load_objects_from_params
  before_action :authorize_article_context
  before_action :record_new_relic_request_attributes
  before_action :store_current_location, unless: :devise_controller?
  before_action :load_html_blocks
  before_action :authorize_collection
  before_action :configure_permitted_parameters, if: :devise_controller?
  skip_before_action :verify_authenticity_token, if: (:devise_controller? && :codespaces_environment?)
  before_action :set_current_user_in_model
  before_action :set_current_session_in_model
  before_action :masquerade_user!
  before_action :check_search_attempt
  after_action :track_action
  after_action :remember_page_for_timeout, unless: :devise_controller?
  around_action :switch_locale

  layout :set_layout

  def switch_locale(&action)
    @dropdown_locales = I18n.available_locales.reject { |locale| %w[en-GB fr-CA].include?(locale.to_s) }

    locale = nil

    # use user-record locale
    if user_signed_in? && !current_user.preferred_locale.blank?
      # the user has set their locale manually; use it.
      locale = current_user.preferred_locale
    end

    # if we can't find that, use session locale
    if locale.nil?
      if session[:current_locale]
        locale = session[:current_locale]
      end
    end

    # if we can't find that, use browser locale
    if locale.nil?
      # the user might their locale set in the browser
      locale = http_accept_language.preferred_language_from(I18n.available_locales)
    end

    if locale.nil? || !I18n.available_locales.include?(locale.to_sym)
      # use the default if the above optiosn didn't work
      locale = I18n.default_locale
    end

    # append region to locale
    related_locales = http_accept_language.user_preferred_languages.select do |loc|
      loc.to_s.include?(locale.to_s) &&                              # is related to the chosen locale (is the locale, or is a regional version of it)
      I18n.available_locales.map { |e| e.to_s }.include?(loc.to_s) # is an available locale
    end

    unless related_locales.empty?
      # first preferred language from the related locales
      locale = http_accept_language.preferred_language_from(related_locales)
    end

    # execute the action with the locale
    I18n.with_locale(locale, &action)
  end

  # Set the current user in Current
  def set_current_user_in_model
    Current.user = current_user
  end

  # Set the current session in Current
  def set_current_session_in_model
    Current.session = session
  end

  def current_user
    return @current_user if @current_user&.present?

    user = super || guest_user

    if user.present?
      ActiveRecord::Associations::Preloader.new(
        records: [user],
        associations: [:privacy_preference]
      ).call
    end

    @current_user = user
  end

  # find the guest user account if a guest user session is currently active
  def guest_user
    @guest_user ||= User.find_by(id: session[:guest_user_id])
  end

  # when the user chooses to transcribe as guest, find guest user id or create new guest user
  def guest_transcription
    return head(:forbidden) unless GUEST_TRANSCRIPTION_ENABLED

    if check_recaptcha(model: @page, attribute: :errors)
      User.find(session[:guest_user_id].nil? ? session[:guest_user_id] = create_guest_user.id : session[:guest_user_id])
      redirect_to controller: 'transcribe', action: 'display_page', page_id: @page.id
    else
      # TODO: Get some kind of flash notification on failure
      flash[:error] = t('layouts.application.recaptcha_validation_failed')
      flash.keep
      redirect_to controller: 'transcribe', action: 'guest', page_id: @page.id
    end
  end

  def create_guest_user
    user = User.new { |user| user.guest = true }
    user.email = "guest_#{Time.now.to_i}#{rand(99)}@example.com"
    user.save(validate: false)
    user
  end

  def remove_col_id
    # if there's a col_id set, needs to be removed to prevent breadcrumb issues
    if session[:col_id]
      session[:col_id] = nil
    end
  end

  # See ActionController::RequestForgeryProtection for details
  # Uncomment the :secret if you're not using the cookie session store
  # protect_from_forgery :secret => 'I Hate InvalidAuthenticityToken'
  rescue_from ActiveRecord::RecordNotFound do |e|
    bad_record_id(e)
  end

  # Garbage ?page= values (e.g. SQL-injection probes from crawlers) should be a
  # client error, not a 500 that ties up an app server process.
  rescue_from WillPaginate::InvalidPage do |e|
    bad_record_id(e)
  end

  def load_objects_from_params
    # this needs to be ordered from the specific to the
    # general, so that parent_id will load the appropriate
    # object without being overridden by child_id.parent
    # whenever both are specified on the parameters

    if params[:ai_transcription_id]
      @ai_transcription = AiTranscription.find(params[:ai_transcription_id])
      @page = @ai_transcription.page
      @work = @page.work
      @collection = @work.collection
    end

    if params[:article_version_id]
      @article_version = ArticleVersion.find(params[:article_version_id])
      @article = @article_version.article
    end
    @article = Article.find(params[:article_id]) if params[:article_id]

    if @article
      @collection = @article.collection
      session_collection_id = session.delete(:col_id)
      if session_collection_id && !params[:collection_id] && !params[:document_set_id]
        # Preserve document set context for legacy links only while access and membership remain valid.
        session_collection = Collection::Lib::SetFriendlyFind.perform(id: session_collection_id)
        if session_collection&.show_to?(current_user) && session_collection.articles.exists?(@article.id)
          @collection = session_collection
        end
      end
    end
    if params[:page_id]
      @page = Page.find(params[:page_id])
      @work = @page.work
      if session[:col_id] != nil
        @collection = set_friendly_collection(session[:col_id]) || @page.collection
        session[:col_id] = nil
      else
        @collection = @page.collection
      end
    end
    if params[:work_id]
      @work = Work.friendly.find(params[:work_id])
      @collection = @work.collection
    end
    if params[:document_set_id]
      @document_set = DocumentSet.friendly.find(params[:document_set_id])
      @collection = @article ? @document_set : @document_set.collection
    end
    if params[:collection_id]
      @collection = set_friendly_collection(params[:collection_id])
    end

    if params[:user_id]
      @user = User.friendly.find(params[:user_id])
    end

    # category stuff may be orthogonal to collections and articles
    if params[:category_id]
      @category = Category.find(params[:category_id])
    end

    # consider loading work and collection from the versions
    if params[:page_version_id]
      @page_version = PageVersion.find(params[:page_version_id])
      @page = @page_version.page
      @work = @page.work
      @collection = @work.collection
    end
    if params[:collection_ids]
      @collection_ids = params[:collection_ids]
    end


    if self.class.module_parent == Thredded && @collection
      Thredded::Engine.routes.default_url_options = { user_slug: @collection.owner.slug, collection_id: @collection.slug }
    else
      Thredded::Engine.routes.default_url_options = { user_slug: 'nil', collection_id: 'nil' }
    end
  end

  def set_friendly_collection(id)
    @collection = Collection::Lib::SetFriendlyFind.perform(id: id, work_reference: @work)
  end

  def article_request?
    @article.present? || params[:article_id].present? || params[:article_version_id].present? ||
      ['article', 'article_version'].include?(controller_name)
  end

  def authorize_article_context
    return unless article_request?
    return head(:not_found) if @article_version && !@article

    # A work or version must not silently replace an explicit URL context.
    if params[:collection_id]
      requested_collection = Collection::Lib::SetFriendlyFind.perform(id: params[:collection_id])
      return head(:not_found) unless requested_collection && requested_collection == @collection
    end

    return head(:not_found) if @article && !@collection
    return unless @collection

    return head(:not_found) unless collection_visible?
    if params[:user_slug]
      requested_owner = User.friendly.find(params[:user_slug], allow_nil: true)
      return head(:not_found) unless requested_owner && requested_owner == @collection.owner
    end

    return unless @article

    return head(:not_found) unless @collection.articles.exists?(@article.id)
    if @document_set
      return head(:not_found) unless document_set_visible?(@document_set) && @document_set.articles.exists?(@article.id)
    end
    if @article_version && @article_version.article_id != @article.id
      head :not_found
    end
  end

  def bad_record_id(e)
    return head(:not_found) if article_request? && e.is_a?(ActiveRecord::RecordNotFound)

    logger.error("Bad record ID exception for params=#{params.inspect}")
    logger.error(e.backtrace[2])
    if @collection
      redirect_to controller: 'collection', action: 'show', collection_id: @collection.id
    else
      redirect_to '/404'
    end

    nil
  end

  def load_html_blocks
    @html_blocks = {}
    page_blocks = PageBlock.where(controller: controller_name, view: action_name)
    page_blocks.each do |b|
      if b && b.html
        begin
          b.rendered_html = render_to_string(inline: b.html)
        rescue StandardError => _e
          b.rendered_html = ''
        end
      else
        b.rendered_html = ''
      end
      @html_blocks[b.tag] = b
    end
  end

  def authorize_collection
    return if params[:controller] == 'iiif'

    return unless @collection

    if self.class.module_parent.name == 'Thredded'
      unless @collection.messageboards_enabled
        flash[:error] = t('message_boards_are_disabled', project: @collection.title)
        redirect_to main_app.user_profile_path(@collection.owner)
      end
    end

    unless collection_visible?
      # second chance?
      unless set_fallback_collection
        flash[:error] = t('unauthorized_collection', project: @collection.title)
        redirect_to main_app.user_profile_path(@collection.owner)
      end
    end
  end

  def collection_visible?
    @collection.show_to?(current_user)
  end
  private :collection_visible?

  def document_set_visible?(document_set)
    document_set.show_to?(current_user)
  end
  private :document_set_visible?

  def set_fallback_collection
    if @work && @work.collection.supports_document_sets
      alternative_set = @work.document_sets.unrestricted.first
      if alternative_set
        @collection = alternative_set
        true
      else
        false
      end
    else
      false
    end
  end

  def configure_permitted_parameters
    devise_parameter_sanitizer.permit(:sign_up) { |u| u.permit(:login, :email, :password, :password_confirmation, :display_name, :activity_email) }
    devise_parameter_sanitizer.permit(:sign_in) { |u| u.permit(:login_id, :login, :email, :password, :remember_me) }
    devise_parameter_sanitizer.permit(:account_update) { |u| u.permit(:login, :email, :password, :current_password, :password_confirmation, :real_name) }
  end

  # Resume an interrupted session before applying the usual sign-in redirects.
  def after_sign_in_path_for(resource)
    resume_path = SessionResume.take(session, resource)
    return resume_path if resume_path

    if current_user.admin
      admin_path
    elsif !session[:user_return_to].blank? && session[:user_return_to] != '/' && !session[:user_return_to].include?('/landing')
      session[:user_return_to]
    elsif current_user.owner
      if current_user.collections.any?
        dashboard_owner_path
      else
        dashboard_startproject_path
      end
    elsif current_user.deeds.any?
      dashboard_watchlist_path
    else
      landing_page_path
    end
  end

  # destroy guest user session if a user signs out, then redirect to root path
  def after_sign_out_path_for(resource)
    if session[:guest_user_id]
      session[:guest_user_id] = nil
    end
    root_path
  end

  # Wrapper around redirect_to for modal ajax forms
  def ajax_redirect_to(options = {}, response_status = {})
    if request.xhr?
      head :created, location: url_for(options)
    else
      redirect_to options, response_status
    end
  end

  private

  def set_layout
    request.xhr? ? false : nil
  end

  def per_page
    return @per_page if defined?(@per_page)

    @per_page = if params[:per_page].present?
                  params[:per_page].to_i
    else
                  default_per_page
    end

    @per_page
  end

  def default_per_page
    # Override in controller for custom defaults
    DEFAULT_PER_PAGE
  end
end

def page_params(page)
  if @collection
    collection = @collection
  else
    collection = page.work.access_object(current_user) || page.work.collection
  end

  if page.status_new?
    if user_signed_in?
      collection_transcribe_page_path(page.work.collection.owner, collection, page.work, page)
    else
      collection_guest_page_path(page.work.collection.owner, collection, page.work, page)
    end
  else
    collection_display_page_path(page.work.collection.owner, collection, page.work, page)
  end
end

def track_action
  extras = {}
  if @collection
    if @collection.is_a? DocumentSet
      extras[:document_set_id] = @collection.id
      extras[:document_set_title] = @collection.title
      extras[:collection_id] = @collection.collection.id
      extras[:collection_title] = @collection.collection.title
    else
      extras[:collection_id] = @collection.id
      extras[:collection_title] = @collection.title
    end
  end
  extras[:work_id] = @work.id if @work
  extras[:work_title] = @work.title if @work
  extras[:page_id] = @page.id if @page
  extras[:page_title] = @page.title if @page
  extras[:article_id] = @article.id if @article
  extras[:article_title] = @article.title if @article
  ahoy.track("#{controller_name}##{action_name}", extras) unless action_name == 'still_editing'
end

def check_api_access
  if (defined? @collection) && @collection
    if @collection.restricted && !@collection.api_access
      if @api_user.nil? || !(@api_user.like_owner?(@collection))
        render status: 403, plain: 'This collection is private.  The collection owner must enable API access to it or make it public for it to appear.'
      end
    end
  end
end

def set_api_user
  @api_user = nil
  authenticate_with_http_token do |token, options|
    @api_user = User.find_by(api_key: token)
  end
end

def check_search_attempt
  if session[:search_attempt_id]
    your_profile = controller_name == 'user' && @user == current_user
    if ['dashboard', 'static'].include?(controller_name) || your_profile
      session[:search_attempt_id] = nil
    end
  end
end

def update_search_attempt_contributions
  if session[:search_attempt_id]
    search_attempt = SearchAttempt.find(session[:search_attempt_id])
    search_attempt.increment!(:contributions)
  end
end

def update_search_attempt_user(user, session_var)
  if session_var[:search_attempt_id]
    search_attempt = SearchAttempt.find(session_var[:search_attempt_id])
    search_attempt.user = user
    search_attempt.owner = user.owner
    search_attempt.save
  end
end


def require_login_for_hidden_page
  return false if user_signed_in?

  response.headers['X-Robots-Tag'] = 'noindex, nofollow, noarchive'
  head :not_found
end

def require_login_for_work_queue
  require_login_for_hidden_page
end

private

def redirect_to_sign_in_for_timed_out_page
  if SessionResume.pending_page?(request) && !user_signed_in?
    redirect_to new_user_session_path, alert: t('devise.failure.timeout')
  end
end

def remember_page_for_timeout
  SessionResume.remember(request, response, current_user)
end

def store_current_location
  return unless request.get? && request.format == Mime[:html]
  return if turbo_frame_request?

  store_location_for(:user, request.url)
end

def check_recaptcha(options)
  return verify_recaptcha(options) if RECAPTCHA_ENABLED

  true
end

def codespaces_environment?
  Rails.env.development? && ENV['CODESPACES'] == 'true'
end
