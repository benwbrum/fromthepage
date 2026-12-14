require 'spec_helper'

describe CookiesController do
  describe '#new' do
    let(:action_path) { new_cooky_path }
    let(:params) { {} }

    let(:subject) { get action_path, params: params, as: :turbo_stream }

    it 'renders status and template' do
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:new)
    end

    context 'when expanded' do
      let(:params) { { expand: true } }

      it 'renders status and template' do
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:new)
      end
    end
  end

  describe '#create' do
    let(:action_path) { cookies_path }
    let(:params) do
      {
        privacy_preference: {
          analytics: true,
          marketing: true
        }
      }
    end

    let(:subject) { post action_path, params: params, as: :turbo_stream }

    it 'renders status and template' do
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:create)

      expect(cookies[:cookies_recorded]).to be_truthy
      expect(cookies[:cookies_analytics]).to be_truthy
      expect(cookies[:cookies_marketing]).to be_truthy
    end

    context 'when logged in' do
      let!(:owner) { create(:unique_user, :owner) }
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:create)

        expect(cookies[:cookies_recorded]).to be_truthy
        expect(cookies[:cookies_analytics]).to be_truthy
        expect(cookies[:cookies_marketing]).to be_truthy
      end
    end

    context 'with CSRF protection enabled' do
      around do |example|
        original = ActionController::Base.allow_forgery_protection
        ActionController::Base.allow_forgery_protection = true
        example.run
      ensure
        ActionController::Base.allow_forgery_protection = original
      end

      let(:subject) { post action_path, params: params, headers: headers, as: :turbo_stream }

      context 'when an anonymous visitor submits from our own origin without a token' do
        let(:headers) { { 'Origin' => 'http://www.example.com' } }

        it 'records the consent' do
          subject

          expect(response).to have_http_status(:ok)
          expect(cookies[:cookies_recorded]).to be_truthy
        end
      end

      context 'when an anonymous visitor submits from another origin' do
        let(:headers) { { 'Origin' => 'https://evil.example' } }

        it 'rejects the request' do
          subject

          expect(response).to have_http_status(:unprocessable_entity)
          expect(cookies[:cookies_recorded]).to be_blank
        end
      end

      context 'when an anonymous visitor submits without an Origin header' do
        let(:headers) { {} }

        it 'rejects the request' do
          subject

          expect(response).to have_http_status(:unprocessable_entity)
        end
      end

      context 'when a signed-in user submits from our own origin without a token' do
        let(:headers) { { 'Origin' => 'http://www.example.com' } }

        it 'rejects the request' do
          login_as create(:unique_user)
          subject

          expect(response).to have_http_status(:unprocessable_entity)
        end
      end
    end
  end
end
