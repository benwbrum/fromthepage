require 'spec_helper'

# The F/OSS release ships without third-party tracking (Ahoy, which stores
# visits in the app's own database, stays).
describe 'Third-party tracking' do
  let(:tracker_hosts) do
    ['googletagmanager.com', 'clarity.ms', 'mxpnl.com', 'mixpanel', 'bentonow.com']
  end

  # Even an install that filled in the old settings gets no tracking scripts.
  before do
    stub_const('GA_ACCOUNT', 'G-TEST')
    stub_const('MIXPANEL_ID', 'mixpanel-test')
    stub_const('CLARITY', 'clarity-test')
    stub_const('BENTO_ENABLED', true)
  end

  def accept_all_cookies
    cookies[:cookies_recorded] = 'true'
    cookies[:cookies_analytics] = 'true'
    cookies[:cookies_marketing] = 'true'
  end

  def expect_no_trackers
    expect(response).to have_http_status(:ok)
    tracker_hosts.each { |host| expect(response.body).not_to include(host) }
  end

  it 'loads no tracking scripts on pages using the application layout' do
    accept_all_cookies
    get new_user_session_path

    expect_no_trackers
  end

  it 'loads no tracking scripts on the landing page' do
    accept_all_cookies
    get root_path

    expect_no_trackers
  end

  context 'when signed in as a user who accepted marketing cookies' do
    before do
      user = create(:unique_user)
      user.create_privacy_preference!(recorded: true, analytics: true, marketing: true)
      login_as user
    end

    it 'loads no tracking scripts on pages using the application layout' do
      get dashboard_watchlist_path

      expect_no_trackers
    end

    it 'loads no tracking scripts on the landing page' do
      # logo: 'true' skips the redirect to the dashboard
      get root_path(logo: 'true')

      expect_no_trackers
    end
  end

  it 'shows no cookie consent banner, since there is nothing to consent to' do
    login_as create(:unique_user)

    get dashboard_watchlist_path

    expect(response.body).not_to include('cookies-banner')
  end

  it 'does not schedule the hosted-site environment check' do
    schedule = YAML.load(ERB.new(Rails.root.join('config', 'recurring.yml').read).result, aliases: true)

    expect(schedule.values.compact.flat_map(&:keys)).not_to include('workers_env_check_job')
  end
end
