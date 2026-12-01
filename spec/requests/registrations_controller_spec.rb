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

  describe 'trial signup routes' do
    context 'when trial signup is enabled' do
      before do
        allow(FeatureFlags).to receive(:enabled?).and_call_original
        allow(FeatureFlags).to receive(:enabled?).with(:trial_signup).and_return(true)
      end

      it 'renders the trial signup form' do
        get users_new_trial_path

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new_trial)
      end

      it 'sets trial account privileges and expiration on the server' do
        expected_paid_date = 2.weeks.from_now

        post users_new_trial_path, params: {
          user: user_attributes.merge(owner: false, paid_date: 10.years.from_now, account_type: 'Staff')
        }

        user = User.find_by!(email: user_attributes[:email])
        expect(user).to be_owner
        expect(user.account_type).to eq('Trial')
        expect(user.paid_date).to be_within(1.minute).of(expected_paid_date)
      end

      it 'renders the trial form again when registration fails' do
        post users_new_trial_path, params: {
          user: user_attributes.merge(real_name: '')
        }

        expect(response).to render_template(:new_trial)
      end
    end

    context 'when trial signup is disabled' do
      before do
        allow(FeatureFlags).to receive(:enabled?).and_call_original
        allow(FeatureFlags).to receive(:enabled?).with(:trial_signup).and_return(false)
      end

      it 'returns not found for the trial signup form' do
        get users_new_trial_path

        expect(response).to have_http_status(:not_found)
      end

      it 'returns not found for trial account creation without creating a user' do
        post users_new_trial_path, params: { user: user_attributes }

        expect(response).to have_http_status(:not_found)
        expect(User.find_by(email: user_attributes[:email])).to be_nil
      end
    end
  end
end
