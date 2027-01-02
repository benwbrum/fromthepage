require 'spec_helper'

describe ArticleController do
  before do
    Current.user = owner
  end

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id) }
  let!(:page) { create(:page, work: work) }
  let!(:category) { create(:category, collection_id: collection.id) }

  describe '#tooltip' do
    let!(:article) { create(:article, collection: collection, pages: [page], categories: [category]) }

    let(:action_path) { article_tooltip_path(article_id: article.id) }
    let(:subject) { get action_path }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(partial: 'article/_tooltip')
    end
  end

  describe '#list' do
    let!(:child_category) { create(:category, collection_id: collection.id, parent_id: category.id) }
    let!(:empty_category) { create(:category, collection_id: collection.id) }
    let!(:categorized_article) { create(:article, collection: collection, pages: [page], categories: [category]) }
    let!(:uncategorized_article) { create(:article, collection: collection, pages: [page]) }

    let(:params) { {} }
    let(:action_path) { collection_subjects_path(owner, collection) }
    let(:subject) { get action_path, params: params }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:list)
    end

    context 'filters' do
      let(:subject) { get action_path, params: params, as: :turbo_stream }

      context 'when page_id param present' do
        let(:params) { { page_id: page.id } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:list)
        end
      end

      context 'when selecting child category' do
        let(:params) { { selected_category_id: child_category.id } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:list)
        end
      end

      context 'when selecting category' do
        let(:params) { { selected_category_id: category.id } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:list)
        end
      end

      context 'when selecting empty category' do
        let(:params) { { selected_category_id: empty_category.id } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:list)
        end
      end

      context 'when selecting uncategorized' do
        let(:params) { { selected_category_id: 'uncategorized' } }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:list)
        end
      end

      context 'when document_set' do
        let!(:document_set) { create(:document_set, collection_id: collection.id, owner_user_id: owner.id) }
        let(:action_path) { collection_subjects_path(owner, document_set) }

        it 'renders status and template' do
          login_as owner
          subject

          expect(response).to have_http_status(:ok)
          expect(response).to render_template(:list)
        end
      end
    end
  end

  describe '#items' do
    let!(:child_category) { create(:category, collection_id: collection.id, parent_id: category.id) }
    let!(:empty_category) { create(:category, collection_id: collection.id) }
    let!(:categorized_article) { create(:article, collection: collection, pages: [page], categories: [category]) }
    let!(:uncategorized_article) { create(:article, collection: collection, pages: [page]) }

    let(:selected_category_id) { category.id }
    let(:params) do
      {
        batch: 0,
        timestamp: Time.now.to_i,
        selected_category_id: selected_category_id
      }
    end

    let(:action_path) { article_items_path(collection_id: collection.slug) }
    let(:subject) { get action_path, params: params }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:_items)
    end

    context 'when uncategorized' do
      let(:selected_category_id) { 'uncategorized' }

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:_items)
      end
    end

    context 'with next batch' do
      let!(:other_articles) { create_list(:article, 3, collection: collection, pages: [page], categories: [category]) }
      before do
        stub_const('ArticleController::ARTICLES_BATCH_SIZE', 3)
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:_items)
      end
    end

    context 'when collection is a document set' do
      let!(:document_set) { create(:document_set, collection_id: collection.id, owner_user_id: owner.id, works: [work]) }
      let(:action_path) { article_items_path(collection_id: document_set.slug) }

      it 'renders subject titles without lazy page count frames' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:_items)
        expect(response.body).to include(categorized_article.title)
        expect(response.body).not_to include('turbo-frame')
        expect(response.body).not_to include('page_counts')
      end
    end
  end

  describe '#page_counts' do
    let!(:article) { create(:article, collection: collection) }
    let(:params) do
      {
        timestamp: Time.now.to_i
      }
    end

    let(:action_path) { article_page_counts_path(collection_id: collection.slug, article_id: article.id) }
    let(:subject) { get action_path, params: params }

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:_page_counts)
    end
  end

  describe '#delete' do
    let!(:article) { create(:article, collection: collection) }

    let(:action_path) { article_delete_path(article_id: article.id, collection_id: collection.id) }
    let(:subject) { delete action_path }

    context 'not authorized' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    context 'success' do
      it 'redirects' do
        login_as owner
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_subjects_path(owner, collection))
      end
    end
  end

  describe '#update' do
    let!(:article) { create(:article, collection: collection) }
    let(:params) { {} }

    let(:action_path) { collection_article_update_path(owner, collection, article) }
    let(:subject) { patch action_path, params: params }

    context 'not authorized' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    it 'redirects' do
      login_as owner
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(collection_article_edit_path(owner, collection, article))
    end

    context 'when failed save' do
      let(:params) do
        {
          article: {
            title: ''
          },
          save: '1'
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response).to render_template(:edit)
      end
    end

    context 'when title duplicates another subject' do
      let!(:article) { create(:article, collection: collection, title: 'Puking') }
      let!(:duplicate_article) { create(:article, collection: collection, title: 'vomit') }
      let(:params) do
        {
          article: {
            title: 'vomit'
          },
          save: '1'
        }
      end

      it 'shows the saved title and offers to merge into the existing subject' do
        login_as owner
        subject

        rendered_page = Capybara.string(response.body)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(rendered_page).to have_css('h1', text: 'Puking')
        expect(rendered_page).to have_css('input#article_title[value="vomit"]')
        expect(rendered_page).to have_link(
          'Merge into "vomit"',
          href: article_combine_duplicate_path(
            article_id: duplicate_article.id,
            from_article_ids: [article.id]
          )
        )
        expect(article.reload.title).to eq('Puking')
      end
    end

    context 'when bibliography XML is unbalanced' do
      let(:params) { { article: { bibliography: '<hi>Unclosed citation' }, save: '1' } }

      it 'shows a validation error and retains the submitted bibliography without saving it' do
        login_as owner
        original = article.bibliography
        subject

        expect(response).to have_http_status(:unprocessable_entity)
        rendered_page = Capybara.string(response.body)
        expect(rendered_page).to have_content('Bibliography contains invalid XML')
        expect(rendered_page.find('#article_bibliography').value).to eq('<hi>Unclosed citation')
        expect(article.reload.bibliography).to eq(original)
      end
    end

    context 'when successful save' do
      let(:params) do
        {
          article: {
            title: 'New title'
          },
          save: '1'
        }
      end

      it 'redirects' do
        login_as owner
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_article_edit_path(owner, collection, article))
      end
    end

    context 'when autolink' do
      let(:params) do
        {
          autolink: '1'
        }
      end

      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:edit)
      end
    end
  end

  describe '#assign_category' do
    let!(:article) { create(:article, collection: collection) }
    let(:params) do
      {
        category_ids: [category.id]
      }
    end

    let(:action_path) { article_article_category_path(article_id: article.id) }
    let(:subject) { post action_path, params: params, as: :turbo_stream }

    context 'not authorized' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    it 'renders status and template' do
      login_as owner
      subject

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:article_category)
    end
  end

  describe '#combine_duplicate' do
    let!(:from_article) { create(:article, collection: collection) }
    let!(:to_article) { create(:article, collection: collection) }
    let(:params) do
      {
        from_article_ids: [from_article.id]
      }
    end

    let(:action_path) { article_combine_duplicate_path(article_id: to_article.id) }
    let(:subject) { post action_path, params: params }

    context 'not authorized' do
      it 'redirects' do
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(dashboard_path)
      end
    end

    it 'redirects' do
      login_as owner
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(collection_article_edit_path(owner, collection, to_article))
    end

    context 'when no from_article_ids passed' do
      let(:params) { {} }

      it 'redirects' do
        login_as owner
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_article_edit_path(owner, collection, to_article))
      end
    end

    context 'when from_article_ids passed does not exist' do
      let(:params) { { from_article_ids: ['non-existing-article-id'] } }

      it 'redirects' do
        login_as owner
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_article_edit_path(owner, collection, to_article))
      end
    end
  end

  describe '#show' do
    let!(:article) { create(:article, collection: collection, pages: [page]) }
    let(:action_path) { article_show_path(article_id: article.id) }
    let(:subject) { get action_path }

    context 'when article_id is missing' do
      let(:action_path) { article_show_path }
      let(:subject) { get action_path }

      it 'returns bad request status' do
        subject

        expect(response).to have_http_status(:bad_request)
      end
    end

    context 'when article_id is provided' do
      it 'renders successfully' do
        subject

        expect(response).to have_http_status(:ok)
      end

      it 'renders UTF-8 graph maps' do
        article.graph_attachment.attach(io: StringIO.new(''), filename: 'graph.png')
        article.map_attachment.attach(io: StringIO.new('<map title="Commonwealth’s"></map>'), filename: 'graph.map')

        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Commonwealth’s')
      end

      it 'renders the subject without its graph when the map file is missing' do
        article.graph_attachment.attach(io: StringIO.new(''), filename: 'graph.png')
        article.map_attachment.attach(io: StringIO.new('<map></map>'), filename: 'graph.map')
        blob = article.map_attachment.blob
        blob.service.delete(blob.key)

        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(I18n.t('article.show.references'))
        expect(response.body).not_to include(I18n.t('article.show.related_subjects'))
        expect(article.reload.map_attachment.blob).to eq(blob)
      end

      it 'still renders when the generated graph cannot be persisted' do
        # Simulate an article that no longer passes validation, so attach's
        # implicit save fails and leaves unsaved blobs on the record.
        allow_any_instance_of(Article).to receive(:save).and_return(false)

        subject

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(I18n.t('article.show.related_subjects_description', article: article.title))
      end

      it 'falls back to the article collection when the session col_id is stale' do
        subject # first visit stores the collection slug in session[:col_id]
        allow(Collection::Lib::SetFriendlyFind).to receive(:perform).and_return(nil)

        subject

        expect(response).to have_http_status(:ok)
        expect(assigns(:collection)).to eq(collection)
      end

      context 'when collection hides notes' do
        before do
          collection.update!(hide_notes: true)
        end

        it 'hides related subjects for anonymous visitors' do
          subject

          expect(response.body).not_to include(I18n.t('article.show.related_subjects'))
          expect(response.body).not_to include(I18n.t('article.show.related_subjects_description', article: article.title))
        end

        it 'hides related subjects for non-owner users' do
          login_as create(:unique_user)

          subject

          expect(response.body).not_to include(I18n.t('article.show.related_subjects'))
        end

        it 'shows related subjects for owners' do
          login_as owner

          subject

          expect(response.body).to include(I18n.t('article.show.related_subjects'))
        end
      end
    end
  end

  describe '#relationship_graph' do
    let!(:article) { create(:article, collection: collection, pages: [page]) }
    let!(:linked_article) { create(:article, collection: collection) }

    before do
      create(:article_article_link, source_article: article, target_article: linked_article)
      linked_article.pages << page
      article.d3js_attachment.purge
    end

    let(:action_path) { collection_article_relationship_graph_path(owner, collection, article) }
    let(:subject) { get action_path }

    it 'returns graph data without authentication' do
      subject

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      node_ids = json['nodes'].map { |n| n['id'] }
      expect(node_ids).to include("S#{article.id}", "S#{linked_article.id}", "D#{page.id}")
      expect(json['links']).to include(a_hash_including('source' => "S#{article.id}", 'target' => "S#{linked_article.id}", 'group' => 'direct'))
      expect(article.reload.d3js_attachment.attached?).to be_truthy
    end

    it 'excludes bio field from article nodes in JSON response' do
      subject

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)

      # Find article nodes (not document nodes)
      article_nodes = json['nodes'].select { |n| n['id'].start_with?('S') }

      # Verify that no article nodes contain bio field
      article_nodes.each do |node|
        expect(node).not_to have_key('bio')
      end
    end

    it 'includes identifier in document nodes' do
      subject

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)

      # Find document nodes (not article nodes)
      document_nodes = json['nodes'].select { |n| n['id'].start_with?('D') }

      # Verify that all document nodes contain identifier field
      expect(document_nodes).not_to be_empty
      document_nodes.each do |node|
        expect(node).to have_key('identifier')
        expect(node['identifier']).to eq(work.identifier)
      end
    end

    context 'when pages_are_not_meaningful' do
      let!(:work_not_meaningful) { create(:work, collection: collection, owner_user_id: owner.id, pages_are_meaningful: false) }
      let!(:page_not_meaningful) { create(:page, work: work_not_meaningful) }
      let!(:article_in_work) { create(:article, collection: collection) }

      before do
        create(:page_article_link, article: article_in_work, work: work_not_meaningful, page: page_not_meaningful)
        article_in_work.d3js_attachment.purge
      end

      it 'includes identifier in work-based document nodes' do
        get collection_article_relationship_graph_path(owner, collection, article_in_work)

        expect(response).to have_http_status(:ok)
        json = JSON.parse(response.body)

        # Find document nodes (not article nodes)
        document_nodes = json['nodes'].select { |n| n['id'].start_with?('D') }

        # Verify that all document nodes contain identifier field
        expect(document_nodes).not_to be_empty
        document_nodes.each do |node|
          expect(node).to have_key('identifier')
          expect(node['identifier']).to eq(work_not_meaningful.identifier)
        end
      end
    end
  end

  describe '#upload_form' do
    let(:action_path) { article_upload_form_path(collection) }
    let(:subject) { get action_path }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_path)
    end

    context 'when no access' do
      let!(:collection) { create(:collection, owner_user_id: owner.id, visibility: :private) }
      let!(:non_owner) { create(:unique_user) }

      it 'returns not found' do
        login_as non_owner
        subject

        expect(response).to have_http_status(:not_found)
        expect(response.headers['Location']).to be_nil
      end
    end

    context 'with access' do
      it 'renders status and template' do
        login_as owner
        subject

        expect(response).to have_http_status(:ok)
        expect(response).to render_template(:upload_form)
      end
    end
  end

  describe '#subject_upload' do
    let(:action_path) { article_subject_upload_path(collection_id: collection.slug) }

    let(:file_path) { Rails.root.join('test_data/imports/subject_upload.csv') }
    let(:file_type) { 'text/csv' }
    let(:params) do
      {
        upload: {
          file: Rack::Test::UploadedFile.new(file_path, file_type)
        }
      }
    end
    let(:subject) { post action_path, params: params }

    it 'redirects' do
      subject

      expect(response).to have_http_status(:redirect)
      expect(response).to redirect_to(dashboard_path)
    end

    context 'when no access' do
      let!(:collection) { create(:collection, owner_user_id: owner.id, visibility: :private) }
      let!(:non_owner) { create(:unique_user) }

      it 'returns not found' do
        login_as non_owner
        subject

        expect(response).to have_http_status(:not_found)
        expect(response.headers['Location']).to be_nil
      end
    end

    context 'with access' do
      it 'redirects' do
        login_as owner
        subject

        expect(response).to have_http_status(:redirect)
        expect(response).to redirect_to(collection_subjects_path(owner, collection))
      end

      context 'incomplete headers' do
        let(:file_path) { Rails.root.join('test_data/imports/wrong_subject_upload.csv') }

        it 'redirects' do
          login_as owner
          subject

          expect(response).to have_http_status(:redirect)
          expect(response).to redirect_to(article_upload_form_path(collection))
        end
      end
    end
  end
end
