require 'spec_helper'

# SEC-07: a signed-in session expires after 24 hours without a request, unless "remember me" was ticked.
describe 'Session timeout' do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:unique_user) }

  def sign_in(account = user, remember_me: '0')
    post user_session_path, params: { user: { login_id: account.login, password: 'password', remember_me: remember_me } }
  end

  # The edit-account page needs a signed-in user; it redirects to sign-in otherwise.
  def signed_in?
    get edit_user_registration_path
    response.status == 200
  end

  it 'keeps the session alive while the user stays active' do
    sign_in

    travel_to(23.hours.from_now) { expect(signed_in?).to be(true) }
    travel_to(46.hours.from_now) { expect(signed_in?).to be(true) }
  end

  it 'signs the user out after 24 hours idle' do
    sign_in

    travel_to((24.hours + 1.minute).from_now) do
      expect(signed_in?).to be(false)
      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:alert]).to eq(I18n.t('devise.failure.timeout'))
    end
  end

  it 'keeps a remembered user signed in past the timeout' do
    sign_in(remember_me: '1')

    travel_to((24.hours + 1.minute).from_now) { expect(signed_in?).to be(true) }
  end

  context 'when returning to a page' do
    let(:user) { create(:unique_user, :owner) }
    let(:collection) { create(:collection, owner_user_id: user.id, visibility: :private) }
    let(:work) { create(:work, collection: collection, owner_user_id: user.id) }
    let!(:page) { create(:page, work: work) }
    let(:settings_path) { edit_collection_path(user, collection) }
    let(:reading_path) { collection_read_work_path(user, collection, work, page: 1) }

    it 'returns an owner to collection settings after signing in again' do
      sign_in
      get settings_path
      expect(response).to have_http_status(:ok)

      travel 24.hours + 1.minute do
        get settings_path
        expect(response).to redirect_to(new_user_session_path)
        follow_redirect!
        sign_in
        expect(response).to redirect_to(settings_path)
        follow_redirect!
        expect(response).to have_http_status(:ok)
      end
    end

    it 'returns to the exact reading page of a private work with its pagination' do
      sign_in
      get reading_path
      expect(response).to have_http_status(:ok)

      travel 24.hours + 1.minute do
        get reading_path
        expect(response).to redirect_to(new_user_session_path)
        sign_in
        expect(response).to redirect_to(reading_path)
        follow_redirect!
        expect(response).to have_http_status(:ok)
      end
    end

    it 'returns to a legacy display URL with its page and collection IDs' do
      legacy_path = display_display_page_path(collection_id: collection.slug, page_id: page.id)
      sign_in
      get legacy_path, params: { unused: 'discarded' }
      expect(response).to have_http_status(:ok)

      travel 24.hours + 1.minute do
        get legacy_path
        expect(response).to redirect_to(new_user_session_path)
        sign_in
        expect(response).to redirect_to(legacy_path)
        follow_redirect!
        expect(response).to have_http_status(:ok)
      end
    end

    it 'returns to a legacy reading URL with its work ID and document-set context' do
      document_set = create(:document_set, :private, collection_id: collection.id, owner_user_id: user.id, works: [work])
      legacy_path = display_read_work_path(collection_id: document_set.slug, document_set_id: document_set.slug,
        page: 1, work_id: work.id)
      sign_in
      get legacy_path
      expect(response).to have_http_status(:ok)

      travel 24.hours + 1.minute do
        get legacy_path
        expect(response).to redirect_to(new_user_session_path)
        sign_in
        expect(response).to redirect_to(legacy_path)
        follow_redirect!
        expect(response).to have_http_status(:ok)
        expect(assigns(:collection)).to eq(document_set)
      end
    end

    it 'only resumes the expired account and consumes the destination on sign-in' do
      visitor = create(:unique_user)
      sign_in
      get reading_path

      travel 24.hours + 1.minute do
        get reading_path
        expect(response).to redirect_to(new_user_session_path)
        sign_in(visitor)
        expect(response).to redirect_to(landing_page_path)
        delete destroy_user_session_path
        sign_in
        expect(response).to redirect_to(dashboard_owner_path)
      end
    end

    it 'uses the current access rules after reauthentication' do
      collaborator = create(:unique_user)
      collection.collaborators << collaborator
      sign_in(collaborator)
      get reading_path
      expect(response).to have_http_status(:ok)

      travel 24.hours + 1.minute do
        get reading_path
        expect(response).to redirect_to(new_user_session_path)
        collection.collaborators.delete(collaborator)
        sign_in(collaborator)
        expect(response).to redirect_to(reading_path)
        follow_redirect!
        expect(response).to redirect_to(user_profile_path(user))
      end
    end

    it 'expires an untouched editor even when its periodic heartbeat is running' do
      editor_path = collection_transcribe_page_path(user, collection, work, page)
      heartbeat_path = collection_transcribe_still_editing_path(user, collection, work, page)
      sign_in
      get editor_path
      expect(response).to have_http_status(:ok)

      started_at = Time.current
      travel_to(started_at + 23.hours) do
        get heartbeat_path, xhr: true
        expect(response).to have_http_status(:ok)
      end
      travel_to(started_at + 24.hours + 1.minute) do
        get heartbeat_path, xhr: true
        expect(response).to have_http_status(:unauthorized)
        get editor_path
        expect(response).to redirect_to(new_user_session_path)
        sign_in
        expect(response).to redirect_to(editor_path)
      end
    end
  end
end
