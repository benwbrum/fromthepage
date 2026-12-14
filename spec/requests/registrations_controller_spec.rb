require 'spec_helper'

RSpec.describe RegistrationsController, type: :request do
  let(:user_attributes) do
    attributes_for(:unique_user).slice(:login, :email, :password, :password_confirmation).merge(
      real_name: 'Registration Test'
    )
  end

  describe 'POST /users' do
    it 'does not count signup from a read-only collection as a contribution' do
      collection = create(:collection, visibility: :read_only, works: [])
      get collection_path(collection.owner, collection)

      post user_registration_path, params: { user: user_attributes }

      user = User.find_by!(email: user_attributes[:email])
      expect(user.deeds.where(collection: collection, deed_type: DeedType::COLLECTION_JOINED)).to be_empty
    end

    it 'still records a join when signing up from a public collection' do
      collection = create(:collection, visibility: :public, works: [])
      get collection_path(collection.owner, collection)

      post user_registration_path, params: { user: user_attributes }

      user = User.find_by!(email: user_attributes[:email])
      expect(user.deeds.where(collection: collection, deed_type: DeedType::COLLECTION_JOINED).count).to eq(1)
    end

    it 'keeps the last HTML page as the return location through cookie consent' do
      get about_us_path

      get new_cooky_path, params: { expand: true }, headers: {
        'Accept' => 'text/vnd.turbo-stream.html, text/html, application/xhtml+xml'
      }

      expect(request.format.to_sym).to eq(:turbo_stream)
      expect(response).to have_http_status(:ok)

      post cookies_path, params: {
        privacy_preference: {
          analytics: true,
          marketing: true
        }
      }, as: :turbo_stream

      post user_registration_path, params: { user: user_attributes }

      expect(response).to redirect_to(about_us_path)

      follow_redirect!

      expect(response).to have_http_status(:ok)
    end

    it 'stores the latest HTML navigation but not an HTML frame or cookie submission' do
      get about_us_path
      get about_path
      get about_us_path, headers: { 'Turbo-Frame' => 'example' }

      post cookies_path, params: {
        privacy_preference: { analytics: true, marketing: true }
      }, headers: { 'Accept' => 'text/html, text/vnd.turbo-stream.html' }

      expect(request.format.to_sym).to eq(:html)
      expect(response).to have_http_status(:ok)

      post user_registration_path, params: { user: user_attributes }

      expect(response).to redirect_to(about_path)
    end

    it 'preserves the last HTML page for sign-in after a cookie request' do
      user = create(:unique_user)
      get about_us_path
      get new_cooky_path, params: { expand: true }, as: :turbo_stream

      post user_session_path, params: { user: { login_id: user.login, password: user.password } }

      expect(response).to redirect_to(about_us_path)
    end

    it 'does not allow registration parameters to create an owner account' do
      attacker_selected_paid_date = 10.years.from_now

      post user_registration_path, params: {
        user: user_attributes.merge(owner: true, paid_date: attacker_selected_paid_date, account_type: 'Staff')
      }

      user = User.find_by!(email: user_attributes[:email])
      expect(user).not_to be_owner
      expect(user.account_type).to be_nil
      expect(user.paid_date).to be_nil
    end
  end

  describe 'POST /users/new_trial' do
    it 'sets trial account privileges and expiration on the server' do
      expected_paid_date = 2.weeks.from_now

      get about_us_path
      post users_new_trial_path, params: {
        user: user_attributes.merge(owner: false, paid_date: 10.years.from_now, account_type: 'Staff')
      }

      expect(response).to redirect_to("#{dashboard_owner_path}#freetrial")
      user = User.find_by!(email: user_attributes[:email])
      expect(user).to be_owner
      expect(user.account_type).to eq('Trial')
      expect(user.paid_date).to be_within(1.minute).of(expected_paid_date)
    end

    it 'renders the trial form when CAPTCHA rejects an unsaved owner' do
      allow_any_instance_of(described_class).to receive(:check_recaptcha).and_return(false)

      post users_new_trial_path, params: { user: user_attributes }

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:new_trial)

      header_links = Nokogiri::HTML(response.body).css('.toolbar_group a.header_link')
      expect(header_links.map { |link| link['href'] }).to include(new_user_registration_path)
    end

    it 'renders the trial form again when registration fails' do
      post users_new_trial_path, params: {
        user: user_attributes.merge(real_name: '')
      }

      expect(response).to render_template(:new_trial)
    end
  end
end
