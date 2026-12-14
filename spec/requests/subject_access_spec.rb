require 'spec_helper'

RSpec.describe 'Subject access', type: :request do
  let(:owner) { create(:unique_user, :owner) }
  let(:visitor) { create(:unique_user) }
  let(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let(:work) { create(:work, collection_id: collection.id, owner_user_id: owner.id) }
  let(:page) { create(:page, work: work) }
  let(:article) do
    create(:article, collection: collection, pages: [page], source_text: 'Subject access description')
  end

  before do
    Current.user = owner
    article
  end

  after { Warden.test_reset! }

  def subject_path(context: collection, route_owner: context.owner, article_id: article.id)
    case endpoint
    when :show
      collection_article_show_path(route_owner, context, article_id)
    when :tooltip
      article_tooltip_path(article_id: article_id, collection_id: context.slug, user_slug: route_owner.slug)
    when :versions
      collection_article_version_path(route_owner, context, article_id)
    when :relationship_graph
      collection_article_relationship_graph_path(route_owner, context, article_id)
    end
  end

  def expect_subject_not_found
    expect(response).to have_http_status(:not_found)
    expect(response.headers['Location']).to be_nil
    expect(response.body).not_to include(article.title, article.source_text)
  end

  shared_examples 'an authorized subject endpoint' do |public_graph: false|
    it 'allows anonymous access to a public subject' do
      get subject_path

      expect(response).to have_http_status(:ok)
    end

    it 'returns 404 for anonymous access to a private subject' do
      collection.update!(visibility: :private)

      get subject_path

      expect_subject_not_found
    end

    it 'returns 404 for signed-in users without private collection access' do
      collection.update!(visibility: :private)
      login_as visitor

      get subject_path

      expect_subject_not_found
    end

    unless public_graph
      it 'returns 404 for a user blocked from a public collection' do
        collection.blocked_users << visitor
        login_as visitor

        get subject_path

        expect_subject_not_found
      end
    end

    it 'allows the private collection owner' do
      collection.update!(visibility: :private)
      login_as owner

      get subject_path

      expect(response).to have_http_status(:ok)
    end

    it 'allows a private collection collaborator' do
      collection.update!(visibility: :private)
      collection.collaborators << visitor
      login_as visitor

      get subject_path

      expect(response).to have_http_status(:ok)
    end

    it 'returns 404 for subjects requested under an unrelated public collection' do
      unrelated = create(:collection, owner_user_id: owner.id)

      get subject_path(context: unrelated)

      expect_subject_not_found
    end

    it 'returns 404 for private subjects requested under an unrelated public collection' do
      collection.update!(visibility: :private)
      unrelated = create(:collection, owner_user_id: owner.id)

      get subject_path(context: unrelated)

      expect_subject_not_found
    end

    it 'returns 404 for an incorrect owner prefix' do
      get subject_path(route_owner: visitor)

      expect_subject_not_found
    end

    it 'returns 404 for an unknown owner prefix' do
      get subject_path.sub(owner.slug, 'missing-subject-owner')

      expect_subject_not_found
    end

    it 'returns 404 for unknown subject IDs' do
      get subject_path(article_id: Article.maximum(:id) + 1)

      expect_subject_not_found
    end

    it 'returns 404 for an unknown collection context' do
      get subject_path.sub(collection.slug, 'missing-subject-context')

      expect_subject_not_found
    end

    it 'returns 404 for another document set in the same collection' do
      set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id)

      get subject_path(context: set)

      expect_subject_not_found
    end

    it 'returns 404 for an inaccessible document set containing the subject' do
      set = create(:document_set, :private, collection_id: collection.id, owner_user_id: owner.id, works: [work])

      get subject_path(context: set)

      expect_subject_not_found
    end
  end

  [:show, :tooltip, :versions, :relationship_graph].each do |action|
    context "for #{action}" do
      let(:endpoint) { action }

      include_examples 'an authorized subject endpoint', public_graph: action == :relationship_graph

      if action == :relationship_graph
        it 'allows a subject through a public set whose parent collection is private' do
          collection.update!(visibility: :private, supports_document_sets: true)
          set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work])

          get subject_path(context: set)

          expect(response).to have_http_status(:ok)
          expect(JSON.parse(response.body)['nodes']).to include(a_hash_including('id' => "S#{article.id}"))
        end
      else
        it 'allows a subject through a public set whose parent collection is private' do
          collection.update!(visibility: :private, supports_document_sets: true)
          set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work])

          get subject_path(context: set)

          expect(response).to have_http_status(:ok)
          expect(response.body).to include(article.title)
        end

        it 'allows a private document set collaborator' do
          collection.update!(visibility: :private, supports_document_sets: true)
          set = create(:document_set, :private, collection_id: collection.id, owner_user_id: owner.id, works: [work])
          set.collaborators << visitor
          login_as visitor

          get subject_path(context: set)

          expect(response).to have_http_status(:ok)
        end
      end
    end
  end

  context 'for relationship graph access through a collection' do
    let(:endpoint) { :relationship_graph }

    it 'serves public graph data even when the visitor signs in with a blocked account' do
      collection.blocked_users << visitor
      login_as visitor

      get subject_path

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['nodes']).to include(a_hash_including('id' => "S#{article.id}"))
    end

    context 'when the private collection has API access enabled' do
      before { collection.update!(visibility: :private, api_access: true) }

      it 'serves graph data to a signed-out visitor' do
        get subject_path

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)['nodes']).to include(a_hash_including('id' => "S#{article.id}"))
      end

      it 'serves graph data to a signed-in visitor without collection access' do
        login_as visitor

        get subject_path

        expect(response).to have_http_status(:ok)
      end

      it 'keeps the subject page private' do
        get collection_article_show_path(owner, collection, article)

        expect_subject_not_found
      end

      it 'returns 404 after API access is disabled' do
        get subject_path
        expect(response).to have_http_status(:ok)

        collection.update!(api_access: false)
        get subject_path

        expect_subject_not_found
      end
    end
  end

  context 'for relationship graph access through a document set' do
    let(:endpoint) { :relationship_graph }
    let(:set) { create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work]) }

    before { collection.update!(visibility: :private, supports_document_sets: true) }

    it 'returns only set data to a signed-out embed even when the collection graph has already been cached' do
      included = create(:article, collection: collection, pages: [page])
      outside_work = create(:work, collection: collection, owner: owner)
      outside_page = create(:page, work: outside_work)
      omitted = create(:article, collection: collection, pages: [outside_page])
      article.pages << outside_page
      create(:article_article_link, source_article: omitted, target_article: article)
      create(:article_article_link, source_article: article, target_article: included)

      login_as owner
      get subject_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(omitted.title)
      reset!

      get subject_path(context: set), headers: { 'Origin' => 'https://discovery.civilwargovernors.org' }

      expect(response).to have_http_status(:ok)
      expect(response.headers['Access-Control-Allow-Origin']).to eq('*')
      expect(response.headers['Cache-Control']).to include('no-store')
      graph = JSON.parse(response.body)
      expect(graph['nodes'].pluck('id')).to contain_exactly("S#{article.id}", "S#{included.id}", "D#{page.id}")
      expect(graph['links']).to include(a_hash_including('source' => "S#{article.id}", 'target' => "S#{included.id}", 'group' => 'direct'))
      expect(graph['links'].flat_map { |link| link.values_at('source', 'target') }).to all(be_in(graph['nodes'].pluck('id')))
      expect(response.body).not_to include(outside_work.title, omitted.title)
    end

    it 'returns work nodes for a set whose works do not use page nodes' do
      work.update!(pages_are_meaningful: false, identifier: 'KYR-0001')

      get subject_path(context: set)

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['nodes']).to include(a_hash_including('id' => "D#{work.id}", 'identifier' => 'KYR-0001'))
    end

    it 'uses the public set when explicitly selected under the parent collection URL' do
      outside_work = create(:work, collection: collection, owner: owner)
      outside_page = create(:page, work: outside_work)
      article.pages << outside_page
      login_as visitor

      get subject_path, params: { document_set_id: set.slug }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['nodes'].pluck('id')).to contain_exactly("S#{article.id}", "D#{page.id}")
      expect(response.body).to include(collection_article_show_path(owner, set, article))
    end

    it 'rejects conflicting set contexts' do
      other_set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work])

      get subject_path(context: set), params: { document_set_id: other_set.slug }

      expect_subject_not_found
    end

    context 'when a private set has a parent collection with Open API enabled' do
      before do
        collection.update!(api_access: true)
        set.update!(visibility: :private)
      end

      it 'serves the set graph to a signed-out visitor and checks API access on each request' do
        outside_work = create(:work, collection: collection, owner: owner)
        article.pages << create(:page, work: outside_work)

        get subject_path(context: set)

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)['nodes'].pluck('id')).to contain_exactly("S#{article.id}", "D#{page.id}")

        collection.update!(api_access: false)
        get subject_path(context: set)

        expect_subject_not_found
      end

      it 'serves the set graph when a signed-out visitor selects the set under the parent URL' do
        get subject_path, params: { document_set_id: set.slug }

        expect(response).to have_http_status(:ok)
        expect(JSON.parse(response.body)['nodes'].pluck('id')).to contain_exactly("S#{article.id}", "D#{page.id}")
      end

      it 'keeps the subject page private' do
        get collection_article_show_path(owner, set, article)

        expect_subject_not_found
      end

      it 'requires a signed-in visitor to have access to the private set' do
        login_as visitor
        get subject_path, params: { document_set_id: set.slug }

        expect_subject_not_found
      end
    end

    it 'allows an authorized collaborator to view a private set graph' do
      set.update!(visibility: :private)
      set.collaborators << visitor
      login_as visitor

      get subject_path(context: set)

      expect(response).to have_http_status(:ok)
    end

    it 'returns 404 when requested under an incorrect owner' do
      get subject_path(context: set, route_owner: visitor)

      expect_subject_not_found
    end

    it 'stops serving the public graph when the subject leaves the set' do
      get subject_path(context: set)
      expect(response).to have_http_status(:ok)

      set.works.delete(work)
      get subject_path(context: set)

      expect_subject_not_found
    end

    it 'stops serving the public graph when the set becomes private' do
      get subject_path(context: set)
      expect(response).to have_http_status(:ok)

      set.update!(visibility: :private)
      get subject_path(context: set)

      expect_subject_not_found
    end
  end

  it 'returns 404 for private subject lists without requiring a subject ID' do
    collection.update!(visibility: :private)

    get collection_subjects_path(owner, collection)

    expect_subject_not_found
  end

  it 'returns 404 for private subject tooltips without collection parameters' do
    collection.update!(visibility: :private)

    get article_tooltip_path(article_id: article.id)

    expect_subject_not_found
  end

  it 'ignores unrelated session context instead of granting access to a private subject' do
    collection.update!(visibility: :private)
    unrelated = create(:collection, owner_user_id: owner.id)
    public_subject = create(:article, collection: unrelated)
    get collection_article_show_path(owner, unrelated, public_subject)
    expect(response).to have_http_status(:ok)

    get article_tooltip_path(article_id: article.id)

    expect_subject_not_found
  end

  it 'preserves valid document set context for legacy subject links' do
    collection.update!(visibility: :private, supports_document_sets: true)
    set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work])
    get collection_article_show_path(owner, set, article)
    expect(response).to have_http_status(:ok)

    get article_tooltip_path(article_id: article.id)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(collection_article_show_path(owner, set, article))
  end

  it 'ignores a session document set after access is revoked' do
    collection.update!(visibility: :private, supports_document_sets: true)
    set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work])
    get collection_article_show_path(owner, set, article)
    expect(response).to have_http_status(:ok)
    set.update!(visibility: :private)

    get article_tooltip_path(article_id: article.id)

    expect_subject_not_found
  end

  it 'does not allow a work parameter to repair an unrelated collection URL' do
    unrelated = create(:collection, owner_user_id: owner.id)

    get collection_article_show_path(owner, unrelated, article), params: { work_id: work.slug }

    expect_subject_not_found
  end

  it 'returns 404 for mismatched article and version parameters' do
    other_article = create(:article, collection: collection)

    get collection_article_version_path(owner, collection, article),
        params: { article_version_id: other_article.article_versions.first.id }

    expect_subject_not_found
  end

  it 'validates an explicitly selected version against the requested collection' do
    unrelated = create(:collection, owner_user_id: owner.id)

    get article_version_list_path,
        params: { article_version_id: article.article_versions.first.id, collection_id: unrelated.slug }

    expect_subject_not_found
  end

  it 'returns 404 for an unknown selected version' do
    get article_version_show_path(article_version_id: ArticleVersion.maximum(:id) + 1)

    expect_subject_not_found
  end

  it 'allows an explicit public document set parameter for a subject in a private collection' do
    collection.update!(visibility: :private, supports_document_sets: true)
    set = create(:document_set, :public, collection_id: collection.id, owner_user_id: owner.id, works: [work])

    get article_tooltip_path(article_id: article.id, document_set_id: set.id)

    expect(response).to have_http_status(:ok)
  end

  it 'rejects an inaccessible document set parameter even when the collection is public' do
    set = create(:document_set, :private, collection_id: collection.id, owner_user_id: owner.id, works: [work])

    get article_tooltip_path(article_id: article.id, collection_id: collection.slug, document_set_id: set.id)

    expect_subject_not_found
  end

  it 'returns 404 for private subject exports through a public collection' do
    collection.update!(visibility: :private)
    unrelated = create(:collection, owner_user_id: owner.id)
    login_as owner

    get collection_subject_distribution_path(owner, unrelated, article)

    expect_subject_not_found
  end

  it 'returns 404 when filtering pages by a subject outside their collection' do
    unrelated = create(:collection, owner_user_id: owner.id)

    get display_read_all_works_path(article_id: article.id, collection_id: unrelated.slug)

    expect_subject_not_found
  end

  it 'does not mutate subjects through an unrelated collection URL' do
    unrelated = create(:collection, owner_user_id: owner.id)
    login_as owner

    patch collection_article_update_path(owner, unrelated, article),
          params: { save: true, article: { title: 'Incorrect context update' } }

    expect_subject_not_found
    expect(article.reload.title).not_to eq('Incorrect context update')
  end

  it 'does not allow signed-in users to mutate private subjects without access' do
    collection.update!(visibility: :private)
    login_as visitor

    patch collection_article_update_path(owner, collection, article),
          params: { save: true, article: { title: 'Unauthorized update' } }

    expect_subject_not_found
    expect(article.reload.title).not_to eq('Unauthorized update')
  end
end
