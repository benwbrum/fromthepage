require 'spec_helper'

RSpec.describe RegistrationsController, type: :request do
  let(:user_attributes) do
    attributes_for(:unique_user).slice(:login, :email, :password, :password_confirmation).merge(
      real_name: 'Registration Test'
    )
  end

  describe 'POST /users' do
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

  describe 'trial owner signup' do
    it 'is not routed' do
      ['GET', 'POST'].each do |method|
        route = Rails.application.routes.recognize_path('/users/new_trial', method: method)
        expect(route[:controller]).not_to eq('registrations')
      rescue ActionController::RoutingError
        next
      end
    end

    it 'does not create an owner account when posting to the old trial path' do
      begin
        post '/users/new_trial', params: { user: user_attributes }
      rescue ActionController::RoutingError
        nil
      end

      user = User.find_by(email: user_attributes[:email])
      expect(user).to be_nil.or(satisfy { |u| !u.owner })
    end

    it 'leaves no trial signup links on pages that used to have them' do
      [
        -> { get new_user_session_path },
        -> { get landing_path },
        -> { get signup_path },
        -> { get about_path },
        -> { get pricing_path },
        -> { post send_contact_email_path }
      ].each do |visit_page|
        instance_exec(&visit_page)

        expect(response).to have_http_status(:ok), request.path
        expect(response.body).not_to include('/users/new_trial'), request.path
      end
    end
  end
end
