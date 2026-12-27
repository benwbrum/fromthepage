require 'spec_helper'

# SEC-07: Rack::Attack throttles on sign-in and on the password reset / unlock emails.
# Test env safelists 127.0.0.1, so every request here comes from a non-local address.
describe 'Login throttling' do
  include ActiveSupport::Testing::TimeHelpers

  # Keep each request sequence in one fixed Rack::Attack counting window.
  around { |example| freeze_time { example.run } }

  before { Rack::Attack.reset! }
  after { Rack::Attack.reset! }

  def sign_in_attempt(login_id, ip:, path: user_session_path)
    post path, params: { user: { login_id: login_id, password: 'wrong password' } },
               env: { 'REMOTE_ADDR' => ip }
  end

  def account_email_request(path, email, ip:)
    post path, params: { user: { email: email } }, env: { 'REMOTE_ADDR' => ip }
  end

  def unique_login
    "nobody_#{SecureRandom.hex(6)}"
  end

  def expect_throttled
    expect(response).to have_http_status(:too_many_requests)
    expect(response.headers['Retry-After'].to_i).to be_positive
  end

  describe 'sign-in per IP' do
    it 'throttles the 31st attempt in a minute from one IP, and not other IPs' do
      30.times { sign_in_attempt(unique_login, ip: '203.0.113.10') }
      expect(response).not_to have_http_status(:too_many_requests)

      sign_in_attempt(unique_login, ip: '203.0.113.10')
      expect_throttled

      sign_in_attempt(unique_login, ip: '203.0.113.11')
      expect(response).not_to have_http_status(:too_many_requests)
    end

    it 'counts the format-suffixed route too' do
      30.times { sign_in_attempt(unique_login, ip: '203.0.113.12') }

      sign_in_attempt(unique_login, ip: '203.0.113.12', path: '/users/sign_in.json')
      expect_throttled
    end

    it 'does not throttle loading the sign-in page' do
      31.times { get new_user_session_path, env: { 'REMOTE_ADDR' => '203.0.113.13' } }

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'sign-in per account' do
    it 'throttles the 11th attempt on one login across IPs, ignoring case and spaces' do
      login = unique_login
      10.times { |i| sign_in_attempt(login, ip: "198.51.100.#{i + 1}") }
      expect(response).not_to have_http_status(:too_many_requests)

      sign_in_attempt(" #{login.upcase} ", ip: '198.51.100.50')
      expect_throttled

      sign_in_attempt(unique_login, ip: '198.51.100.51')
      expect(response).not_to have_http_status(:too_many_requests)
    end
  end

  describe 'password reset and unlock emails' do
    it 'throttles the 6th request for one email in an hour, across both forms and IPs' do
      email = "#{unique_login}@example.com"
      3.times { |i| account_email_request(user_password_path, email, ip: "192.0.2.#{i + 1}") }
      2.times { |i| account_email_request(user_unlock_path, email, ip: "192.0.2.#{i + 10}") }
      expect(response).not_to have_http_status(:too_many_requests)

      account_email_request(user_password_path, email.upcase, ip: '192.0.2.20')
      expect_throttled
    end

    it 'throttles the 21st request in an hour from one IP' do
      20.times { account_email_request(user_password_path, "#{unique_login}@example.com", ip: '192.0.2.30') }
      expect(response).not_to have_http_status(:too_many_requests)

      account_email_request(user_unlock_path, "#{unique_login}@example.com", ip: '192.0.2.30')
      expect_throttled
    end
  end

  it 'still lets localhost through in the test env' do
    login = unique_login
    11.times { sign_in_attempt(login, ip: '127.0.0.1') }

    expect(response).not_to have_http_status(:too_many_requests)
  end
end
