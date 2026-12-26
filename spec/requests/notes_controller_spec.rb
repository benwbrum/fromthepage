require 'spec_helper'

describe NotesController do
  before do
    Current.user = owner
  end

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id) }
  let!(:page) { create(:page, work: work) }
  let!(:note) { create(:note, collection_id: collection.id, work_id: work.id, page_id: page.id, user_id: owner.id) }

  # Race condition fix
  before do
    Note.left_outer_joins(:collection)
      .where(collections: { id: nil })
      .delete_all
  end

  describe '#index' do
    let(:action_path) { collection_notes_path(collection_id: collection.slug) }
    let(:params) { {} }

    let(:subject) { get action_path, params: params }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:index)
    end

    context 'filters and paginate' do
      let(:params) { { search: note.title } }
      let(:subject) { get action_path, params: params, as: :turbo_stream }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:index)
      end
    end

    context 'sort by user' do
      let(:params) { { sort: 'user', order: 'ASC' } }
      let(:subject) { get action_path, params: params, as: :turbo_stream }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:index)
      end
    end

    context 'sort by note' do
      let(:params) { { sort: 'note', order: 'DESC' } }
      let(:subject) { get action_path, params: params, as: :turbo_stream }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:index)
      end
    end

    context 'sort by page' do
      let(:params) { { sort: 'page', order: 'ASC' } }
      let(:subject) { get action_path, params: params, as: :turbo_stream }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:index)
      end
    end

    context 'sort by work' do
      let(:params) { { sort: 'work', order: 'DESC' } }
      let(:subject) { get action_path, params: params, as: :turbo_stream }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:index)
      end
    end

    it 'lists public collection notes for visitors' do
      subject

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(note.title)
    end

    context 'without collection_id' do
      let(:action_path) { notes_path }

      before { collection.update!(visibility: :private) }

      it 'denies signed-out visitors' do
        subject

        expect(response).to redirect_to(dashboard_path)
        expect(response.body).not_to include(note.title)
      end

      it 'denies site-wide Turbo searches even for collection owners' do
        login_as owner
        get action_path, params: { search: note.title }, as: :turbo_stream

        expect(response).to redirect_to(dashboard_path)
        expect(response.body).not_to include(note.title)
      end

      it 'keeps the site-wide listing available to administrators' do
        login_as create(:unique_user, :admin)
        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(note.title)
      end
    end
  end

  describe '#edit' do
    let(:action_path) { edit_note_path(note.id) }
    let(:params) { {} }

    let(:subject) { get action_path, params: params, as: :turbo_stream }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit)
    end

    it 'renders public notes for visitors' do
      subject

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(note.body)
    end

    it 'uses the page collection for a note linked only to a page' do
      note.update_columns(collection_id: nil, work_id: nil)
      subject

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(note.body)
    end

    context 'with a private collection' do
      before { collection.update!(visibility: :private) }

      it 'denies signed-out visitors' do
        subject

        expect(response).to redirect_to(dashboard_path)
        expect(response.body).not_to include(note.body)
      end

      it 'checks the note even when another visible collection is supplied' do
        other_owner = create(:unique_user, :owner)
        other_collection = create(:collection, owner_user_id: other_owner.id)
        login_as other_owner
        get action_path, params: { collection_id: other_collection.slug }, as: :turbo_stream

        expect(response).to redirect_to(dashboard_path)
        expect(response.body).not_to include(note.body)
      end

      it 'uses the work collection for a note linked only to a work' do
        note.update_columns(collection_id: nil, page_id: nil)
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(note.body)
      end

      it 'renders the note for a collaborator' do
        collaborator = create(:unique_user)
        collection.collaborators << collaborator
        login_as collaborator
        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(note.body)
      end

      it 'renders the note for an administrator' do
        login_as create(:unique_user, :admin)
        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(note.body)
      end
    end

    it 'denies notes without an owning collection' do
      note.update_columns(collection_id: nil, page_id: nil, work_id: nil)
      subject

      expect(response).to redirect_to(dashboard_path)
      expect(response.body).not_to include(note.body)
    end

    context 'when editing' do
      let(:params) { { editing: true } }

      it 'renders status and template' do
        collection.update!(visibility: :private)
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
      end
    end
  end

  describe '#create' do
    let(:action_path) { notes_path(collection_id: collection.id, work_id: work.id, page_id: page.id) }
    let(:params) { { note: { body: 'New note' } } }

    let(:subject) { post action_path, params: params, as: :turbo_stream }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(root_path)
    end

    context 'success' do
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:create)
      end
    end

    context 'error' do
      let(:params) { { note: { body: '' } } }
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:create)
      end
    end
  end

  describe '#update' do
    let(:action_path) { note_path(note) }
    let(:params) { { note: { body: 'Edited note' } } }

    let(:subject) { put action_path, params: params, as: :turbo_stream }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(root_path)
    end

    context 'success' do
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update)
      end
    end

    context 'error' do
      let(:params) { { note: { body: '' } } }
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:update)
      end
    end
  end

  describe '#destroy' do
    let(:action_path) { note_path(note) }

    let(:subject) { delete action_path, as: :turbo_stream }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(root_path)
    end

    context 'logged in' do
      it 'renders status' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:destroy)
      end
    end
  end

  describe '#discussions' do
    let(:action_path) { collection_page_discussions_path(owner, collection) }

    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:discussions)
    end

    context 'with pages that have inconsistent note data' do
      let!(:page_with_notes) { create(:page, work: work, last_note_updated_at: 1.day.ago) }
      let!(:page_without_notes) { create(:page, work: work, last_note_updated_at: 1.day.ago) }

      before do
        # Create a note for the first page
        create(:note, collection_id: collection.id, work_id: work.id, page_id: page_with_notes.id, user_id: owner.id)
      end

      it 'handles pages with missing notes gracefully' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:discussions)
        expect(response.body).to include(page_with_notes.title)
        # The page without notes should not appear since we added joins(:notes)
      end
    end
  end
end
