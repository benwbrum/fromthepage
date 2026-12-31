require 'spec_helper'

describe CollectionController do
  before do
    Current.user = owner
  end

  let!(:owner) { create(:unique_user, :owner) }
  let!(:user) { create(:unique_user) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }

  describe '#search_users' do
    let(:action_path) { collection_search_users_path(collection_id: collection.slug) }
    let(:params) { { term: 'Search' } }

    let(:subject) { get action_path, params: params }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_path)
    end

    it 'redirects' do
      login_as user
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(collection_path(collection.owner, collection))
    end

    context 'when user_type owner' do
      let(:params) { { term: 'Search', user_type: 'owner' } }

      it 'renders status and json' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response.content_type).to eq('application/json; charset=utf-8')
      end
    end

    context 'when user_type blocked' do
      let(:params) { { term: 'Search', user_type: 'blocked' } }

      it 'renders status and json' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response.content_type).to eq('application/json; charset=utf-8')
      end
    end

    context 'when user_type reviewer' do
      let(:params) { { term: 'Search', user_type: 'reviewer' } }

      it 'renders status and json' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response.content_type).to eq('application/json; charset=utf-8')
      end
    end

    context 'when user_type collaborator (default)' do
      let(:params) { { term: 'Search' } }

      it 'renders status and json' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response.content_type).to eq('application/json; charset=utf-8')
      end

      it 'finds users by display name' do
        matching_user = create(:unique_user,
                               login: 'jsmith1776',
                               email: 'john.smith@google.com',
                               real_name: 'John Smith')

        expect(matching_user.display_name).to eq('jsmith1776')

        login_as owner
        get action_path, params: { term: 'jsmith1776' }

        result_ids = JSON.parse(response.body)['results'].map { |result| result['id'] }
        expect(result_ids).to include(matching_user.id)
      end
    end
  end

  describe '#needs_transcription_pages' do
    let(:action_path) { collection_needs_transcription_path(owner, collection) }

    it 'returns not found and discourages indexing when logged out' do
      get action_path

      expect(response).to have_http_status(:not_found)
      expect(response.headers['X-Robots-Tag']).to eq('noindex, nofollow, noarchive')
    end
  end

  # SEC-04: the facet config page is owner-only.
  describe '#facets' do
    let!(:coverage) { create(:metadata_coverage, collection: collection, key: "facet-#{SecureRandom.hex(4)}") }
    let!(:facet_config) { create(:facet_config, metadata_coverage: coverage) }
    let(:action_path) { collection_facets_path(owner, collection) }

    it 'renders the config form for the owner' do
      login_as owner
      get action_path

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:facets)
      expect(response.body).to include(coverage.key)
      expect(response.body).to include("action=\"#{facets_update_path}\"")
    end

    it 'redirects a non-owner to the collection page' do
      login_as user
      get action_path

      expect(response).to redirect_to(collection_path(owner, collection))
    end

    it 'redirects a signed-out user to the dashboard' do
      get action_path

      expect(response).to redirect_to(dashboard_path)
    end

    it 'posts the parent collection id from a document set' do
      collection.update!(supports_document_sets: true)
      document_set = create(:document_set, collection_id: collection.id, owner_user_id: owner.id)
      login_as owner
      get collection_facets_path(owner, document_set)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(coverage.key)
      expect(response.body).to include("name=\"collection_id\" id=\"collection_id\" value=\"#{collection.id}\"")
    end
  end

  describe '#edit' do
    let(:action_path) { edit_collection_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit)
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_tasks' do
    let!(:collection) { create(:collection, owner_user_id: owner.id, field_based: true, transcription_fields: []) }
    let(:action_path) { edit_tasks_collection_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_tasks)
    end

    it 'hides the "let transcribers split works" setting when the owner is not opted into segmentation' do
      login_as owner
      get action_path

      expect(response.body).not_to include('name="collection[allow_transcriber_segmentation]"')
    end

    it 'shows the "let transcribers split works" setting when the owner is opted into segmentation' do
      owner.update!(segmentation_enabled: true)
      login_as owner
      get action_path

      expect(response.body).to include('name="collection[allow_transcriber_segmentation]"')
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_look' do
    let(:action_path) { edit_look_collection_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_look)
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_privacy' do
    let!(:collaborator) { create(:unique_user) }
    let!(:noncollaborator) { create(:unique_user) }
    let!(:blocked_user) { create(:unique_user) }

    let!(:collection) do
      create(:collection, owner_user_id: owner.id, field_based: true, collaborators: [collaborator], blocked_users: [blocked_user])
    end
    let(:action_path) { edit_privacy_collection_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_privacy)
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_help' do
    let!(:collection) { create(:collection, owner_user_id: owner.id, transcription_conventions: 'Convention') }
    let(:action_path) { edit_help_collection_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_help)
    end

    context 'when one work with custom transcription convention' do
      let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, transcription_conventions: 'Custom') }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit_help)
      end
    end

    context 'when more than one work with custom transcription convention' do
      let!(:works) do
        create_list(:work, 2, collection: collection, owner_user_id: owner.id, transcription_conventions: 'Custom')
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit_help)
      end
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_quality_control' do
    let!(:reviewer) do
      create(:user, email: "#{SecureRandom.base64(4)}@email.com", login: SecureRandom.base64(4).to_s)
    end
    let!(:collection) do
      create(:collection, owner_user_id: owner.id, field_based: true, reviewers: [reviewer])
    end
    let(:action_path) { edit_quality_control_collection_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_quality_control)
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_danger' do
    let(:action_path) { edit_danger_collection_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_danger)
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#edit_buttons' do
    let(:action_path) { collection_editor_button_edit_path(collection_id: collection.id) }

    let(:subject) { get action_path }

    it 'renders status and template when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit_buttons)
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#update_buttons' do
    let(:action_path) { collection_editor_button_update_path(collection_id: collection.id) }
    let(:params) { { collection: { buttons: {} } } }

    let(:subject) { post action_path, params: params }

    it 'updates when accessed by owner' do
      login_as owner
      subject

      expect(response).to have_http_status(:redirect)
    end

    context 'when accessed by non-owner user' do
      it 'redirects to collection show page' do
        login_as user
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_path(owner, collection))
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'redirects to dashboard' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end
  end

  describe '#update' do
    let(:scope) { nil }
    let(:params) { {} }
    let(:action_path) { collection_update_path(collection.id, scope: scope) }

    let(:subject) { post action_path, params: params, as: :turbo_stream }

    context 'when scope edit' do
      let(:scope) { 'edit' }
      let(:params) { { collection: { title: 'New Collection Title' } } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_general)
      end
    end

    context 'when scope edit with legend' do
      let(:scope) { 'edit' }
      let(:params) { { collection: { legend: '<p>This is a legend for the collection</p>' } } }

      it 'renders status and template and updates legend' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_general)
        expect(collection.reload.legend).to eq('<p>This is a legend for the collection</p>')
      end
    end

    context 'when scope edit_tasks' do
      let(:scope) { 'edit_tasks' }
      let(:params) { { collection: { text_language: 'eng', field_based: true } } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_tasks)
      end

      it 'persists the allow_transcriber_segmentation setting' do
        login_as owner
        post action_path, params: { collection: { allow_transcriber_segmentation: '1' } }, as: :turbo_stream

        expect(collection.reload.allow_transcriber_segmentation?).to be(true)
      end
    end

    context 'when scope edit_look' do
      let(:scope) { 'edit_look' }
      let(:params) { { collection: { alphabetize_work: 'eng' } } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_look)
      end
    end

    context 'when scope edit_look with legend' do
      let(:scope) { 'edit_look' }
      let(:params) { { collection: { legend: '<p>This is a legend for the look settings</p>' } } }

      it 'renders status and template and updates legend' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_look)
        expect(collection.reload.legend).to eq('<p>This is a legend for the look settings</p>')
      end
    end

    context 'when scope edit_look with hide_notes' do
      let(:scope) { 'edit_look' }
      let(:params) { { collection: { hide_notes: true } } }

      it 'renders status and template and updates hide_notes' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_look)
        expect(collection.reload.hide_notes).to be(true)
      end
    end

    context 'when scope edit_privacy' do
      let!(:collaborator) do
        create(:user, email: "#{SecureRandom.base64(4)}@email.com", login: SecureRandom.base64(4).to_s)
      end
      let!(:noncollaborator) do
        create(:user, email: "#{SecureRandom.base64(4)}@email.com", login: SecureRandom.base64(4).to_s)
      end
      let!(:blocked_user) do
        create(:user, email: "#{SecureRandom.base64(4)}@email.com", login: SecureRandom.base64(4).to_s)
      end

      let!(:collection) do
        create(:collection, owner_user_id: owner.id, field_based: true, collaborators: [collaborator], blocked_users: [blocked_user])
      end

      let(:scope) { 'edit_privacy' }
      let(:params) { { collection: { api_access: true } } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_privacy)
        expect(response.body).to include('<div id="collection-tabs">')
      end
    end

    context 'when scope edit_help' do
      let(:scope) { 'edit_help' }
      let(:params) { { collection: { transcription_conventions: '<b> New conventions </b>' } } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_help)
      end
    end

    context 'when scope edit_quality_control' do
      let(:scope) { 'edit_quality_control' }
      let(:params) { { collection: { review_type: 'optional' } } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_quality_control)
      end
    end

    context 'when scope edit_danger' do
      let(:scope) { 'edit_danger' }
      let(:params) { { collection: { is_active: false } } }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update_danger)
      end
    end
  end

  describe '#blank_collection' do
    let(:action_path) { collection_blank_collection_path(collection.id) }
    let(:subject) { post action_path }

    it 'redirects' do
      login_as owner
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(collection_path(owner, collection))
    end
  end

  describe '#delete' do
    let(:action_path) { collection_delete_collection_path(collection.id) }
    let(:subject) { delete action_path }

    it 'redirects' do
      login_as owner
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_owner_path)
    end
  end

  describe '#works_list' do
    let(:action_path) { collection_works_list_path(owner, collection) }
    let(:params) { {} }
    let(:subject) { get action_path, params: params }

    it 'returns 404 when the slug matches neither a collection nor a document set' do
      get collection_works_list_path(owner, 'missing-collection')

      expect(response).to have_http_status(:not_found)
    end

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:works_list)
    end

    context 'when accessed by non-owner user' do
      it 'renders status and template' do
        login_as user
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:works_list)
      end
    end

    context 'when accessed by unauthenticated user' do
      it 'renders status and template' do
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:works_list)
      end
    end

    context 'with filters' do
      let(:work) { create(:work, collection: collection) }
      let(:subject) { get action_path, params: params, as: :turbo_stream }

      context 'search filter' do
        let(:params) { { search: work.title, order: 'ASC' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:works_list)
        end
      end

      context 'show filter' do
        let(:params) { { show: 'need_transcription', order: 'DESC' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:works_list)
        end
      end

      context 'sort by activity' do
        let(:params) { { sort: 'activity', order: 'ASC' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:works_list)
        end
      end

      context 'sort by collaboration' do
        let(:params) { { sort: 'collaboration', order: 'DESC' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:works_list)
        end
      end

      context 'per_page all' do
        let(:params) { { per_page: -1 } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:works_list)
        end
      end
    end
  end

  describe '#restrict_transcribed' do
    let!(:work) { create(:work, collection: collection) }
    let!(:work_statistic) { create(:work_statistic, work_id: work.id, complete: 100) }

    let(:action_path) { collection_restrict_transcribed_path(collection_id: collection) }

    subject { post action_path, as: :turbo_stream }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:restrict_transcribed)
    end

    context 'when document set' do
      let(:document_set) { create(:document_set, collection_id: collection.id, owner_user_id: owner.id, works: [work]) }

      let(:action_path) { collection_restrict_transcribed_path(collection_id: document_set) }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:restrict_transcribed)
      end
    end
  end

  describe '#search with a missing collection or document set' do
    it 'returns 404 when the slug cannot be resolved' do
      get collection_search_path(owner, 'missing-collection'), params: { term: 'example' }

      expect(response).to have_http_status(:not_found)
    end
  end

  describe '#search' do
    let!(:document_set) { create(:document_set, collection_id: collection.id, owner_user_id: owner.id, works: [work]) }
    let!(:work) { create(:work, collection: collection, owner_user_id: owner.id) }
    let!(:page) { create(:page, work: work) }
    let!(:category) { create(:category, collection_id: collection.id) }
    let!(:article) { create(:article, collection: collection, pages: [page]) }

    let(:action_path) { collection_search_path(owner, collection) }
    let(:params) { { term: page.title } }

    let(:subject) { get action_path, params: params }

    before do
      VCR.configure { |c| c.allow_http_connections_when_no_cassette = true }

      stub_const('ELASTIC_ENABLED', true)

      CollectionsIndex.import collection.reload
      DocumentSetsIndex.import document_set.reload
      WorksIndex.import collection.works
      PagesIndex.import collection.works.flat_map(&:pages)
      ArticlesIndex.import article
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

    context 'when document set' do
      let(:action_path) { collection_search_path(owner, document_set) }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:search)
      end
    end
  end

  describe '#one_off_list' do
    let(:action_path) { collection_one_off_list_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:one_off_list)
    end
  end

  describe '#recent_contributor_list' do
    let(:action_path) { collection_recent_contributor_list_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:recent_contributor_list)
    end
  end

  describe '#show' do
    let(:action_path) { collection_path(owner, collection) }
    let(:subject) { get action_path }

    context 'when collection does not exist' do
      it 'redirects to dashboard' do
        get "/#{owner.slug}/nonexistent-collection"

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'when slug starts with a number' do
      let!(:collection1) { create(:collection, owner_user_id: owner.id, slug: '123-collection', title: "Collection1Title") }
      let!(:collection2) { create(:collection, owner_user_id: owner.id, slug: "#{collection1.id}-text", title: "Collection2Title") }

      it 'renders the collection show page for the correct collection' do
        get "/#{owner.slug}/#{collection1.slug}"
        expect(response.body).to include(collection1.title)
        get "/#{owner.slug}/#{collection2.slug}"
        expect(response.body).to include(collection2.title)
        get "/#{owner.slug}/#{collection1.id}"
        expect(response.body).to include(collection1.title)
        get "/#{owner.slug}/#{collection2.id}"
        expect(response.body).to include(collection2.title)

        login_as owner
        ['subjects', 'page-notes', 'statistics', 'edit', 'recent_contributor_list', 'export'].each do |subpage|
          get "/#{owner.slug}/#{collection1.slug}/#{subpage}"
          expect(response.body).to include(collection1.title)
          get "/#{owner.slug}/#{collection2.slug}/#{subpage}"
          expect(response.request.path).to eq("/#{owner.slug}/#{collection2.slug}/#{subpage}")
          expect(response.body).not_to include(collection1.title)
          expect(response.body).to include(collection2.title)
        end
      end
    end


    context 'when facets are enabled' do
      let!(:collection) { create(:collection, owner_user_id: owner.id, facets_enabled: true) }

      context 'when user is logged in' do
        it 'renders the facet form' do
          login_as user
          subject

          expect(response).to have_http_status(:ok)
          expect(response.body).to include('facet-label')
        end
      end

      context 'when user is not logged in' do
        it 'does not render the facet form' do
          subject

          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('facet-label')
        end

        it 'does not process facet search parameters from URL' do
          get action_path, params: { search: { s1: ['test'] } }

          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('facet-label')
          # Verify that facet filtering was not applied by checking @search is not set
          expect(assigns(:search)).to be_nil
        end
      end
    end

    context 'when facets are not enabled' do
      let!(:collection) { create(:collection, owner_user_id: owner.id, facets_enabled: false) }

      it 'does not render the facet form' do
        login_as user
        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('facet-label')
      end
    end

    context 'when owner has document_sets_on_owner_page flag set' do
      let(:gri_owner) { create(:unique_user, :owner, document_sets_on_owner_page: true) }
      let!(:gri_collection) { create(:collection, owner_user_id: gri_owner.id, supports_document_sets: true) }
      let!(:doc_set) { create(:document_set, collection_id: gri_collection.id, owner_user_id: gri_owner.id, visibility: :public, title: 'My Document Set') }
      let!(:work) { create(:work, collection: gri_collection, owner_user_id: gri_owner.id) }

      it 'shows document sets instead of works on the collection landing page' do
        get collection_path(gri_owner, gri_collection)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(doc_set.title)
        expect(response.body).not_to include(work.title)
      end
    end

    context 'when the collection is read only' do
      before do
        collection.update!(visibility: :read_only)
        collection.pages.first.update!(status: :needs_review)
      end

      it 'hides pages that need work buttons for a regular user' do
        login_as user
        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('Pages That Need Transcription')
        expect(response.body).not_to include('Pages That Need Review')
      end
    end

    context 'when the document set is read only' do
      let!(:document_set) do
        create(:document_set, :read_only, collection: collection, owner: owner, works: collection.works)
      end

      before do
        document_set.pages.first.update!(status: :needs_review)
      end

      it 'hides pages that need work buttons for a regular user' do
        login_as user
        get collection_path(owner, document_set)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('Pages That Need Transcription')
        expect(response.body).not_to include('Pages That Need Review')
      end
    end
  end

  describe '#deeds' do
    let(:action_path) { collection_deeds_path(owner, collection) }
    let(:subject) { get action_path, params: params, as: :turbo_stream }

    let(:params) do
      {
        types: DeedType.collection_edits,
        limit: 20,
        long_view: true
      }
    end

    it 'renders status and template' do
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:_deeds)
    end

    # Check the allowed indexes because MariaDB can pick different plans on small tables.
    def feed_indexes(&request)
      queries = []
      capture = ->(event) { queries << event.payload[:sql] if event.payload[:name] == 'Deed Load' }
      ActiveSupport::Notifications.subscribed(capture, 'sql.active_record', &request)
      queries.sole[/FORCE INDEX \(([^)]+)\)/, 1].to_s.split(/,\s*/)
    end

    let(:timeline_indexes) do
      %w[index_deeds_on_collection_id_and_created_at index_deeds_on_work_id_and_created_at]
    end

    it 'uses only scoped timeline indexes without a type filter' do
      indexes = feed_indexes { get action_path, params: params.except(:types), as: :turbo_stream }

      expect(response).to have_http_status(:ok)
      expect(indexes).to match_array(timeline_indexes)
    end

    it 'allows scoped type indexes when all the deeds are work additions' do
      Deed.insert_all!([{
        collection_id: collection.id, work_id: collection.works.first.id, user_id: user.id,
        deed_type: DeedType::WORK_ADDED, prerender: 'work added', created_at: 1.hour.ago
      }])

      indexes = feed_indexes { subject }

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).css('.deed-short_content')).to be_empty
      expect(indexes).to match_array(timeline_indexes + %w[
        index_deeds_on_collection_id_and_deed_type_and_created_at
        index_deeds_on_work_id_and_deed_type_and_user_id_and_created_at
      ])
    end

    it 'limits the document set feed after filtering works, deed types and deleted users' do
      work, other_work = collection.works
      document_set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work])
      deleted = create(:unique_user, deleted: true)
      deed = { collection_id: collection.id, work_id: work.id, user_id: user.id, deed_type: DeedType::PAGE_TRANSCRIPTION }
      Deed.insert_all!([
        deed.merge(created_at: 5.hours.ago, prerender: 'oldest'),
        deed.merge(created_at: 4.hours.ago, prerender: 'newest eligible'),
        deed.merge(created_at: 3.hours.ago, prerender: 'another work', work_id: other_work.id),
        deed.merge(created_at: 2.hours.ago, prerender: 'excluded type', deed_type: DeedType::WORK_ADDED),
        deed.merge(created_at: 1.hour.ago, prerender: 'deleted contributor', user_id: deleted.id)
      ])

      indexes = feed_indexes do
        get collection_deeds_path(owner, document_set), params: params.merge(limit: 1), as: :turbo_stream
      end

      expect(response).to have_http_status(:ok)
      expect(indexes).to include('index_deeds_on_work_id_and_deed_type_and_user_id_and_created_at')
      entries = Nokogiri::HTML(response.body).css('.deed-short_content')
      expect(entries.map { |entry| entry.text.strip }).to eq(['newest eligible'])
    end
  end
end
