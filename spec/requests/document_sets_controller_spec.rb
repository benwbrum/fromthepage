require 'spec_helper'

describe DocumentSetsController do
  let(:owner) { User.first }
  let(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:document_set) { create(:document_set, collection_id: collection.id, owner_user_id: owner.id) }

  describe '#index' do
    let(:params) { {} }
    let(:action_path) { document_sets_path(collection_id: collection.id) }

    subject { get action_path, params: params }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_path)
    end

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:index)
    end

    context 'with search filter' do
      let(:work) { create(:work, collection: collection) }
      let(:params) { { search: work.title } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:index)
      end
    end
  end

  describe '#settings' do
    let(:action_path) { collection_settings_path(owner, document_set) }

    subject { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:settings)
    end
  end

  describe '#settings_privacy' do
    let(:action_path) { collection_settings_privacy_path(owner, document_set) }

    subject { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:settings_privacy)
    end
  end

  describe '#settings_works' do
    let(:action_path) { collection_settings_works_path(owner, document_set) }
    let(:params) { {} }

    subject { get action_path, params: params }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:settings_works)
    end

    context 'with filters' do
      let(:work) { create(:work, collection: collection) }
      subject { get action_path, params: params, as: :turbo_stream }

      context 'search filter' do
        let(:params) { { search: work.title, order: 'ASC' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:settings_works)
        end
      end

      context 'show included filter' do
        let(:params) { { show: 'included', order: 'DESC' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:settings_works)
        end
      end

      context 'show not_included filter' do
        let(:params) { { show: 'not_included', order: 'DESC' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:settings_works)
        end
      end
    end
  end

  describe '#update' do
    let(:scope) { nil }
    let(:params) { {} }

    let(:action_path) { document_set_path(document_set, collection_id: document_set.slug, scope: scope) }

    subject { put action_path, params: params, as: :turbo_stream }

    context 'when scope edit' do
      let(:scope) { 'edit' }

      let(:params) do
        {
          document_set: {
            title: 'New title',
            description: 'New description',
            picture: Rack::Test::UploadedFile.new(Rails.root.join('test_data/images/pages/sanskrit.jpg'), 'images/jpg')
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

    context 'when scope edit_privacy' do
      let(:scope) { 'edit_privacy' }

      let(:params) do
        {
          document_set: {
            visibility: 'public'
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

  describe '#destroy' do
    let(:action_path) { document_set_path(document_set, collection_id: collection) }

    subject { delete action_path }

    it 'renders status and template' do
      login_as owner
      subject

      follow_redirect!
      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:index)
    end
  end

  # SEC-10: the collection that was checked and the set that was changed came from different
  # params, so the owner of any collection could change or delete anyone's document sets.
  describe 'authorization' do
    let!(:set_owner) { create(:unique_user, :owner) }
    let!(:set_collection) { create(:collection, :docset_enabled, owner_user_id: set_owner.id) }
    let!(:work) { create(:work, collection: set_collection, owner_user_id: set_owner.id) }
    let!(:victim_set) do
      create(:document_set, :public, title: 'Victim set', collection_id: set_collection.id, owner_user_id: set_owner.id, works: [work])
    end

    let!(:attacker) { create(:unique_user, :owner) }
    let!(:attacker_collection) { create(:collection, :docset_enabled, owner_user_id: attacker.id) }
    let!(:attacker_set) { create(:document_set, collection_id: attacker_collection.id, owner_user_id: attacker.id) }
    let!(:admin) { create(:unique_user, :admin) }

    let(:requests) do
      {
        index: -> { get document_sets_path(collection_id: set_collection) },
        new: -> { get new_document_set_path(collection_id: set_collection) },
        create: -> { post document_set_create_path(collection_id: set_collection), params: { document_set: { title: 'Injected' } } },
        transfer_form: -> { get document_set_transfer_form_path(collection_id: set_collection) },
        transfer: -> { post document_set_transfer_works_path(collection_id: set_collection) },
        assign_works: -> { post document_set_assign_works_path(collection_id: set_collection) },
        settings: -> { get collection_settings_path(set_owner, victim_set) },
        settings_privacy: -> { get collection_settings_privacy_path(set_owner, victim_set) },
        settings_works: -> { get collection_settings_works_path(set_owner, victim_set) },
        edit_set_collaborators: -> { get collection_edit_set_collaborators_path(set_owner, victim_set, victim_set) },
        search_collaborators: -> { get document_sets_search_collaborators_path(collection_id: victim_set, term: 'a') },
        add_set_collaborator: lambda {
          post document_sets_add_set_collaborator_path, params: { collection_id: victim_set.slug, collaborator_id: attacker.id }
        },
        remove_set_collaborator: lambda {
          post document_sets_remove_set_collaborator_path, params: { collection_id: victim_set.slug, collaborator_id: attacker.id }
        },
        update_works: lambda {
          post document_sets_update_works_path(collection_id: victim_set),
               params: { document_set_id: victim_set.slug, works: { work.id => { included: 'false' } } }
        },
        update: -> { put document_set_path(victim_set, collection_id: victim_set), params: { document_set: { title: 'Hacked' } } },
        destroy: -> { delete document_set_path(victim_set, collection_id: set_collection) }
      }
    end

    def expect_unchanged
      expect(set_collection.document_sets.reload).to eq([victim_set])
      expect(victim_set.reload).to have_attributes(title: 'Victim set', work_ids: [work.id], collaborators: [])
    end

    it 'denies signed-out users on every action' do
      requests.each_value do |request|
        request.call

        expect(response).to have_http_status(:see_other)
        expect(response).to redirect_to(dashboard_path)
      end
      expect_unchanged
    end

    it "denies another collection's owner on every action" do
      login_as attacker
      requests.each_value do |request|
        request.call

        expect(response).to have_http_status(:see_other)
        expect(flash[:error]).to eq(I18n.t('permission_denied'))
      end
      expect_unchanged
    end

    it 'lets the owner and admins open every page' do
      [set_owner, admin].each do |user|
        login_as user
        [:index, :new, :transfer_form, :settings, :settings_privacy, :settings_works, :edit_set_collaborators, :search_collaborators].each do |name|
          requests[name].call

          expect(response).to have_http_status(:ok), "#{name}: #{response.status}"
        end
      end
    end

    context "when an owner passes their own collection_id with someone else's set" do
      before { login_as attacker }

      # The scoped lookup raises RecordNotFound, which ApplicationController#bad_record_id
      # turns into a redirect (it's a 404 only without @collection).
      it 'does not find the set to update, change works in, or delete it' do
        [attacker_collection, attacker_set].each do |own|
          put document_set_path(victim_set, collection_id: own), params: { document_set: { title: 'Hacked' } }, as: :turbo_stream
          expect(response).to have_http_status(:found)

          post document_sets_update_works_path(collection_id: own),
               params: { document_set_id: victim_set.slug, works: { work.id => { included: 'false' } } }, as: :turbo_stream
          expect(response).to have_http_status(:found)

          delete document_set_path(victim_set, collection_id: own)
          expect(response).to have_http_status(:found)
        end
        expect_unchanged
      end

      it "shows their own set's settings, not the one in document_set_id" do
        get collection_settings_path(attacker, attacker_set), params: { document_set_id: victim_set.slug }

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('Victim set')
      end

      it "does not add another collection's works to their own set" do
        post document_sets_update_works_path(collection_id: attacker_set),
             params: { document_set_id: attacker_set.slug, works: { work.id => { included: 'true' } } }, as: :turbo_stream

        expect(response).to have_http_status(:ok)
        expect(attacker_set.reload.works).to be_empty
      end

      it 'does not move a set into another collection, or give it another owner' do
        put document_set_path(attacker_set, collection_id: attacker_set), as: :turbo_stream, params: {
          document_set: { title: 'Moved', collection_id: set_collection.id, owner_user_id: set_owner.id }
        }
        expect(attacker_set.reload).to have_attributes(title: 'Moved', collection: attacker_collection, owner: attacker)

        # The test DB isn't reset between runs, so the title has to be unique
        title = "Created #{SecureRandom.hex(6)}"
        post document_set_create_path(collection_id: attacker_collection), params: {
          document_set: { title: title, visibility: 'public', collection_id: set_collection.id, owner_user_id: set_owner.id }
        }
        expect(DocumentSet.find_by!(title: title)).to have_attributes(collection: attacker_collection, owner: attacker)
        expect_unchanged
      end
    end

    it 'lets the owner add and remove works and collaborators' do
      login_as set_owner
      other_work = create(:work, collection: set_collection, owner_user_id: set_owner.id)

      post document_sets_update_works_path(collection_id: victim_set), as: :turbo_stream, params: {
        document_set_id: victim_set.slug, works: { work.id => { included: 'false' }, other_work.id => { included: 'true' } }
      }
      expect(victim_set.reload.work_ids).to eq([other_work.id])

      requests[:add_set_collaborator].call
      expect(victim_set.reload.collaborators).to eq([attacker])
      requests[:remove_set_collaborator].call
      expect(victim_set.reload.collaborators).to be_empty
    end

    it 'does not delete on GET' do
      login_as set_owner
      get '/document_sets/destroy', params: { document_set_id: victim_set.id }

      expect_unchanged
    end
  end
end
