require 'spec_helper'

# SEC-07: a signed-in session expires after 30 minutes without a request, unless "remember me" was ticked.
describe 'Session timeout' do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:unique_user) }

  def sign_in(remember_me: '0')
    post user_session_path, params: { user: { login_id: user.login, password: 'password', remember_me: remember_me } }
  end

  # The edit-account page needs a signed-in user; it redirects to sign-in otherwise.
  def signed_in?
    get edit_user_registration_path
    response.status == 200
  end

  it 'keeps the session alive while the user stays active' do
    sign_in

    travel_to(20.minutes.from_now) { expect(signed_in?).to be(true) }
    travel_to(40.minutes.from_now) { expect(signed_in?).to be(true) }
  end

  it 'signs the user out after 30 minutes idle' do
    sign_in

    travel_to(31.minutes.from_now) do
      expect(signed_in?).to be(false)
      expect(flash[:alert]).to eq(I18n.t('devise.failure.timeout'))
    end
  end

  it 'keeps a remembered user signed in past the timeout' do
    sign_in(remember_me: '1')

    travel_to(31.minutes.from_now) { expect(signed_in?).to be(true) }
  end
end
