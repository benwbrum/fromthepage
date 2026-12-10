class CookiesController < ApplicationController
  def new
    @expand = ActiveRecord::Type::Boolean.new.cast(params[:expand])
    @privacy_preference = PrivacyPreference.new

    respond_to(&:turbo_stream)
  end

  def create
    Cookies::Create.new(
      cookies: cookies,
      privacy_preference_params: privacy_preference_params,
      user: current_user
    ).call

    respond_to(&:turbo_stream)
  end

  private

  # Anonymous visitors may submit the consent banner from an edge-cached page
  # (see EdgeCacheable), whose CSRF token belongs to no session. Their choice
  # only sets consent cookies, so a same-origin Origin header stands in for the
  # token. Signed-in and guest users still need a valid token.
  def verified_request?
    super || (current_user.nil? && request.origin.present? && request.origin == request.base_url)
  end

  def privacy_preference_params
    params.require(:privacy_preference).permit(:analytics, :marketing)
  end
end
