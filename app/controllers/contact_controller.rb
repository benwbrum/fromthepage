require 'uri'

class ContactController < ApplicationController
  include ApplicationHelper
  include ContactHelper

  def form
    if contact_form_token.to_s != params[:token]
      raise ActionController::RoutingError.new('Not Found')
    end
  end

  def send_email
    render
    email = params[email_param]
    return unless allowed_contact_email?(email)

    ContactMailer.contact(
      first_name: params[:first_name],
      last_name:  params[:last_name],
      email:      email,
      reason:     params[:reason],
      more:       params[:more]
    ).deliver!
  end

  private

  def allowed_contact_email?(email)
    email.is_a?(String) && URI::MailTo::EMAIL_REGEXP.match?(email) &&
      !email.casecmp?('testing@example.com') && !email.match?(/phema/i)
  end
end
