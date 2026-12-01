require 'spec_helper'

RSpec.describe 'Trial signup links' do
  let(:trial_path) { '/users/new_trial' }

  def set_trial_signup(enabled)
    allow(FeatureFlags).to receive(:enabled?).and_call_original
    allow(FeatureFlags).to receive(:enabled?).with(:trial_signup).and_return(enabled)
  end

  def trial_link_count
    Nokogiri::HTML(response.body).css("a[href='#{trial_path}']").size
  end

  pages = {
    'sign in' => -> { get new_user_session_path },
    'landing' => -> { get landing_path },
    'signup' => -> { get signup_path },
    'software' => -> { get about_path },
    'pricing' => -> { get pricing_path },
    'contact thank you' => -> { post send_contact_email_path }
  }

  pages.each do |name, visit_page|
    describe "#{name} page" do
      it 'links to trial signup when enabled' do
        set_trial_signup(true)

        instance_exec(&visit_page)

        expect(response).to have_http_status(:ok)
        expect(trial_link_count).to be_positive
      end

      it 'has no trial signup links when disabled' do
        set_trial_signup(false)

        instance_exec(&visit_page)

        expect(response).to have_http_status(:ok)
        expect(trial_link_count).to eq(0)
      end
    end
  end

  it 'offers a contact link instead of an organization account on the signup page when disabled' do
    set_trial_signup(false)

    get signup_path

    contact_links = Nokogiri::HTML(response.body).css('a').select { |a| a.text.strip == 'Contact Us' }
    expect(contact_links).not_to be_empty
  end

  it 'hides the free trial box on the landing page when disabled' do
    set_trial_signup(false)

    get landing_path

    expect(response.body).not_to include('Start a Free Trial')
  end
end
