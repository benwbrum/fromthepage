require 'spec_helper'

describe WorkController do
  before do
    Current.user = owner
  end

  let(:owner) { User.find_by(owner: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id) }
  let!(:page) { create(:page, work: work) }
  let!(:article) { create(:article, collection: collection, pages: [page]) }

  describe '#download' do
    let(:download_path) { download_collection_work_path(owner, collection, work) }

    it 'redirects signed-out visitors to sign in even when downloads are enabled' do
      collection.update!(user_download: true)

      get download_path

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'redirects signed-out visitors with a wildcard Accept header' do
      get download_path, headers: { 'Accept' => '*/*' }

      expect(response).to redirect_to(new_user_session_path)
    end

    it 'allows an owner to open the download page' do
      login_as owner

      get download_path

      expect(response).to render_template(:download)
    end

    it 'allows signed-in readers when downloads are enabled' do
      collection.update!(user_download: true)
      login_as create(:unique_user)

      get download_path

      expect(response).to render_template(:download)
    end

    it 'redirects readers when downloads are disabled' do
      collection.update!(user_download: false)
      login_as create(:unique_user)

      get download_path

      expect(response).to redirect_to(collection_path(owner, collection))
    end
  end

  describe 'metadata description authorization' do
    let(:user) { create(:unique_user) }

    shared_examples 'read-only metadata' do
      it 'redirects non-owners away from the description editor' do
        login_as user

        get describe_collection_work_path(owner, access_object, work)

        expect(response).to redirect_to(metadata_overview_collection_work_path(owner, access_object, work))
        follow_redirect!
        expect(response.body).not_to include(describe_collection_work_path(owner, access_object, work))
      end

      it 'does not let non-owners save metadata directly' do
        login_as user
        original_metadata = work.metadata_description

        patch save_description_collection_work_path(owner, access_object, work), params: {
          fields: { '0' => { label: 'Restricted field', value: 'Restricted value' } },
          save_to_transcribed: '1'
        }

        expect(response).to redirect_to(metadata_overview_collection_work_path(owner, access_object, work))
        expect(work.reload.metadata_description).to eq(original_metadata)
      end

      it 'still lets the owner open the description editor' do
        login_as owner

        get describe_collection_work_path(owner, access_object, work)

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:describe)
      end
    end

    context 'when the collection is read-only' do
      before { collection.update!(visibility: :read_only) }

      let(:access_object) { collection }

      include_examples 'read-only metadata'
    end

    context 'when the document set is read-only' do
      let!(:document_set) do
        create(:document_set, :read_only, owner_user_id: owner.id, collection_id: collection.id, works: [work])
      end
      let(:access_object) { document_set }

      include_examples 'read-only metadata'
    end
  end

  describe '#edit' do
    let(:action_path) { edit_collection_work_path(owner, collection, work) }
    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit)
    end

    context 'when user is not logged in' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'when user is not an owner' do
      let(:user) { User.where(owner: false).first }

      it 'redirects' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_tasks' do
    let(:action_path) { edit_tasks_collection_work_path(owner, collection, work) }
    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_tasks)
    end

    context 'when user is not logged in' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'when user is not an owner' do
      let(:user) { User.where(owner: false).first }

      it 'redirects' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_metadata' do
    let(:action_path) { edit_metadata_collection_work_path(owner, collection, work) }
    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_metadata)
    end

    context 'when user is not logged in' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'when user is not an owner' do
      let(:user) { User.where(owner: false).first }

      it 'redirects' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_privacy' do
    let(:action_path) { edit_privacy_collection_work_path(owner, collection, work) }
    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_privacy)
    end

    context 'when user is not logged in' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'when user is not an owner' do
      let(:user) { User.where(owner: false).first }

      it 'redirects' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_danger' do
    let(:action_path) { edit_danger_collection_work_path(owner, collection, work) }
    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_danger)
    end

    context 'when user is not logged in' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'when user is not an owner' do
      let(:user) { User.where(owner: false).first }

      it 'redirects' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#delete' do
    let(:other_work) { create(:work, collection: collection, owner_user_id: owner.id) }

    before do
      other_work.slugs.create!(slug: work.id.to_s)
      login_as owner
    end

    it 'deletes only the work shown on the settings page' do
      get edit_danger_collection_work_path(owner, collection, work)
      link = Capybara.string(response.body).find('#collection-settings a[data-turbo-method="delete"]')

      delete link[:href], as: :turbo_stream

      expect(Work.exists?(id: work.id)).to be(false)
      expect(Work.exists?(id: other_work.id)).to be(true)
    end

    it 'also treats work_id on an older delete link as a primary key' do
      delete work_delete_path(work_id: work.id), as: :turbo_stream

      expect(Work.exists?(id: work.id)).to be(false)
      expect(Work.exists?(id: other_work.id)).to be(true)
    end
  end

  describe '#update' do
    let(:scope) { nil }
    let(:params) { {} }
    let(:action_path) { work_update_path(id: work.id, scope: scope) }

    let(:subject) { post action_path, params: params, as: :turbo_stream }

    context 'when scope edit' do
      let(:scope) { 'edit' }

      let(:params) do
        {
          work: {
            title: 'New title',
            description: '<b> New description </b>',
            collection_id: collection.id,
            transcription_conventions: 'New transcription conventions'
          }
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_general)
      end

      it 'updates only the submitted work when another work used its ID as a slug' do
        other_collection = create(:collection, owner_user_id: owner.id)
        other_work = other_collection.works.first
        other_work.slugs.create!(slug: work.id.to_s)
        login_as owner

        expect { subject }.not_to change { other_work.reload.attributes }
        expect(work.reload.title).to eq('New title')
      end

      it 'ignores another work with a matching current numeric slug' do
        other_work = create(:work, collection: collection, owner_user_id: owner.id)
        other_work.update_column(:slug, work.id.to_s)
        login_as owner

        expect { subject }.not_to change { other_work.reload.attributes }
        expect(work.reload.title).to eq('New title')
      end

      it 'does not treat a numeric prefix as a work ID' do
        login_as owner
        post work_update_path(id: "#{work.id}-invalid"), params: params, as: :turbo_stream

        expect(response).to have_http_status(:bad_request)
        expect(work.reload.title).not_to eq('New title')
      end

      it 'does not let an owner of another collection edit this work' do
        login_as create(:unique_user, :owner)

        expect { subject }.not_to change { work.reload.attributes }
        expect(response).to redirect_to(dashboard_path)
      end

      context 'when changed collection_id' do
        let!(:collection_2) { create(:collection, owner_user_id: owner.id) }
        let(:params) do
          {
            work: {
              title: 'New title',
              description: '<b> New description </b>',
              collection_id: collection_2.id,
              transcription_conventions: 'New transcription conventions'
            }
          }
        end

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:update_general)
          expect(work.reload.collection).to eq(collection_2)
        end

        it 'does not move the work to a collection the editor cannot manage' do
          collection_2.update!(owner: create(:unique_user, :owner))
          login_as owner

          expect { subject }.not_to change { work.reload.attributes }
          expect(response).to redirect_to(dashboard_path)
        end
      end

      context 'failed update' do
        let(:params) do
          {
            work: {
              title: '',
              description: ''
            }
          }
        end

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:update_general)
        end
      end
    end

    context 'when scope tasks' do
      let(:scope) { 'edit_tasks' }

      let(:params) do
        {
          work: {
            collection_id: collection.id,
            supports_translation: true
          }
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_tasks)
      end
    end

    context 'when scope metadata' do
      let(:scope) { 'edit_metadata' }

      let(:params) do
        {
          work: {
            collection_id: collection.id,
            author: 'Author'
          }
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_metadata)
      end
    end

    context 'when scope privacy' do
      let(:scope) { 'edit_privacy' }

      let(:params) do
        {
          work: {
            collection_id: collection.id,
            scribes_can_edit_title: true
          }
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_privacy)
      end
    end
  end

  describe '#search' do
    let(:action_path) { collection_work_search_path(owner, collection, work) }
    let(:params) { { term: page.title } }

    let(:subject) { get action_path, params: params }

    before do
      VCR.configure { |c| c.allow_http_connections_when_no_cassette = true }

      stub_const('ELASTIC_ENABLED', true)

      CollectionsIndex.import collection.reload
      WorksIndex.import collection.works
      PagesIndex.import collection.works.flat_map(&:pages)
    end

    after do
      VCR.configure { |c| c.allow_http_connections_when_no_cassette = false }
    end

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:search)
    end
  end

  describe 'work metadata versions' do
    let!(:older_version) do
      create(
        :metadata_description_version,
        work: work,
        user: owner,
        version_number: 1,
        metadata_description: [{ 'label' => 'Date', 'value' => '1901' }].to_json
      )
    end
    let!(:current_version) do
      create(
        :metadata_description_version,
        work: work,
        user: owner,
        version_number: 2,
        metadata_description: [{ 'label' => 'Date', 'value' => '1902' }].to_json
      )
    end

    describe 'GET #description_versions' do
      it 'shows a restore button to an owner for a previous version' do
        login_as owner

        get description_versions_collection_work_path(
          owner,
          collection,
          work,
          metadata_description_version_id: older_version.id
        )

        rendered_page = Capybara.string(response.body)
        expect(rendered_page).to have_css(
          "form.diff-title-action input[type='submit'][value='Restore'][title='Replace the current work metadata with this version']"
        )
      end

      it 'does not show a restore button for the current version' do
        login_as owner

        get description_versions_collection_work_path(owner, collection, work)

        expect(response.body).not_to include('diff-title-action')
      end

      it 'does not show a restore button to a non-owner' do
        login_as create(:unique_user)

        get description_versions_collection_work_path(
          owner,
          collection,
          work,
          metadata_description_version_id: older_version.id
        )

        expect(response.body).not_to include('diff-title-action')
      end
    end

    describe 'PATCH #restore_description_version' do
      let(:action_path) do
        restore_description_version_collection_work_path(
          owner,
          collection,
          work,
          metadata_description_version_id: older_version.id
        )
      end

      it 'restores the selected metadata and records a new version for the owner' do
        login_as owner

        expect { patch action_path }.to change { work.metadata_description_versions.count }.by(1)

        expect(response).to redirect_to(describe_collection_work_path(owner, collection, work))
        expect(work.reload.metadata_description).to eq(older_version.metadata_description)
        expect(work.metadata_description_versions.first.user).to eq(owner)
        expect(flash[:notice]).to be_present
      end

      it 'does not allow a non-owner to restore metadata' do
        user = create(:unique_user)
        login_as user
        original_metadata = work.metadata_description

        patch action_path

        expect(response).to redirect_to(dashboard_path)
        expect(work.reload.metadata_description).to eq(original_metadata)
      end

      it 'does not restore a version belonging to another work' do
        other_work = create(:work, collection: collection, owner_user_id: owner.id)
        other_version = create(
          :metadata_description_version,
          work: other_work,
          user: owner,
          metadata_description: [{ 'label' => 'Date', 'value' => '1800' }].to_json
        )
        login_as owner

        patch restore_description_version_collection_work_path(
          owner,
          collection,
          work,
          metadata_description_version_id: other_version.id
        )

        expect(response).to redirect_to(description_versions_collection_work_path(owner, collection, work))
        expect(work.reload.metadata_description).not_to eq(other_version.metadata_description)
        expect(flash[:error]).to be_present
      end
    end
  end
end
