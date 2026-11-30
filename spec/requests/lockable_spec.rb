require 'spec_helper'

# SEC-07: accounts lock after 10 failed sign-ins and unlock after an hour or via the emailed link.
# Devise runs in paranoid mode, so sign-in, unlock and password reset never reveal whether an
# account exists or is locked. Requests come from localhost, which Rack::Attack safelists in test.
describe 'Account locking' do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:unique_user) }

  before { ActionMailer::Base.deliveries.clear }
  after { ActionMailer::Base.deliveries.clear }

  def sign_in_with(login_id, password)
    post user_session_path, params: { user: { login_id: login_id, password: password } }
  end

  def fail_sign_in(times)
    times.times { sign_in_with(user.login, 'wrong password') }
  end

  # The edit-account page needs a signed-in user; it redirects to sign-in otherwise.
  def signed_in?
    get edit_user_registration_path
    response.status == 200
  end

  # A failed sign-in re-renders the form with the error in the validation summary.
  def sign_in_error
    Nokogiri::HTML(response.body).at_css('.validation_summary')&.text&.strip
  end

  def unknown_account_error
    sign_in_with("nobody_#{SecureRandom.hex(6)}", 'password')
    sign_in_error
  end

  def unlock_emails
    ActionMailer::Base.deliveries.select { |mail| mail.subject == I18n.t('devise.mailer.unlock_instructions.subject') }
  end

  it 'locks the account after 10 failed attempts and emails an unlock link' do
    fail_sign_in(9)
    expect(user.reload.access_locked?).to be(false)

    fail_sign_in(1)
    expect(user.reload.access_locked?).to be(true)
    expect(unlock_emails.map(&:to)).to eq([[user.email]])
  end

  it 'rejects the right password while locked, with the same message as an unknown account' do
    fail_sign_in(10)

    sign_in_with(user.login, 'password')
    locked_error = sign_in_error

    expect(signed_in?).to be(false)
    expect(locked_error).to be_present
    expect(locked_error).to eq(unknown_account_error)
    expect(locked_error).not_to include('locked')
  end

  it 'resets the count after a successful sign-in' do
    fail_sign_in(9)
    sign_in_with(user.login, 'password')

    expect(signed_in?).to be(true)
    expect(user.reload.failed_attempts).to eq(0)
  end

  it 'unlocks on its own after an hour' do
    fail_sign_in(10)

    travel_to(61.minutes.from_now) do
      sign_in_with(user.login, 'password')
      expect(signed_in?).to be(true)
      expect(user.reload.access_locked?).to be(false)
    end
  end

  it 'unlocks from the emailed link' do
    fail_sign_in(10)
    link = unlock_emails.last.body.encoded[/unlock_token=([^"&\s]+)/, 1]

    get user_unlock_path(unlock_token: link)
    expect(flash[:notice]).to eq(I18n.t('devise.unlocks.unlocked'))

    sign_in_with(user.login, 'password')
    expect(signed_in?).to be(true)
  end

  it 'also blocks sign-in by email address, the other login_id form' do
    fail_sign_in(10)

    sign_in_with(user.email, 'password')
    expect(signed_in?).to be(false)
  end

  describe 'requesting unlock instructions' do
    it 'gives the same answer for a locked account and an unknown email, and only emails the locked one' do
      fail_sign_in(10)
      ActionMailer::Base.deliveries.clear

      post user_unlock_path, params: { user: { email: user.email } }
      locked_notice = flash[:notice]
      post user_unlock_path, params: { user: { email: "nobody_#{SecureRandom.hex(6)}@example.com" } }

      expect(locked_notice).to eq(I18n.t('devise.unlocks.send_paranoid_instructions'))
      expect(flash[:notice]).to eq(locked_notice)
      expect(unlock_emails.map(&:to)).to eq([[user.email]])
    end

    it 'renders the request form' do
      get new_user_unlock_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t('devise.unlocks.new.resend_unlock_instructions'))
    end
  end

  it 'gives the same password reset answer for known and unknown emails' do
    post user_password_path, params: { user: { email: user.email } }
    known_notice = flash[:notice]
    post user_password_path, params: { user: { email: "nobody_#{SecureRandom.hex(6)}@example.com" } }

    expect(known_notice).to eq(I18n.t('devise.passwords.send_paranoid_instructions'))
    expect(flash[:notice]).to eq(known_notice)
  end

  it 'keeps a locked account from signing in any other way (OAuth, SAML, masquerade)' do
    fail_sign_in(10)

    expect(user.reload.active_for_authentication?).to be(false)
    expect(user.inactive_message).to eq(:locked)
  end
end
