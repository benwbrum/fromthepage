require 'spec_helper'

describe EdgeCacheable, type: :request do
  let(:owner) { create(:unique_user, :owner) }
  let(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:work) { create(:work, collection: collection, owner_user_id: owner.id) }
  let(:page) { create(:page, work: work, position: 1, title: 'Page 1') }

  let(:display_path) { collection_display_page_path(owner, collection, work, page) }

  # Production profiles only authorized (admin) requests, so anonymous responses
  # carry no profiler cookie; test env profiles everything by default.
  # Test env also turns CSRF protection off; production renders token fields.
  around do |example|
    original_mode = Rack::MiniProfiler.config.authorization_mode
    original_forgery = ActionController::Base.allow_forgery_protection
    Rack::MiniProfiler.config.authorization_mode = :allow_authorized
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    Rack::MiniProfiler.config.authorization_mode = original_mode
    ActionController::Base.allow_forgery_protection = original_forgery
  end

  def expect_edge_cacheable(tags)
    expect(response).to have_http_status(:ok)
    expect(response.headers['Cache-Control']).to include('public', 's-maxage=600', 'max-age=0')
    expect(response.headers['Cache-Control']).not_to include('private')
    expect(response.headers['Cache-Tag']).to eq(tags)
    expect(response.headers['Set-Cookie']).to be_blank
  end

  def expect_not_edge_cacheable
    expect(response.headers['Cache-Control'].to_s).not_to include('public')
    expect(response.headers['Cache-Tag']).to be_nil
  end

  context 'with an anonymous, cookie-less visitor on a public collection' do
    it 'marks the page overview cacheable, tagged by collection, work and page' do
      get display_path

      expect_edge_cacheable("c-#{collection.id},w-#{work.id},p-#{page.id}")
    end

    it 'marks a HEAD request cacheable' do
      head display_path

      expect_edge_cacheable("c-#{collection.id},w-#{work.id},p-#{page.id}")
    end

    it 'marks the work contents cacheable, tagged by collection and work' do
      get collection_work_contents_path(owner, collection, work)

      expect_edge_cacheable("c-#{collection.id},w-#{work.id}")
    end

    it 'marks the transcription help cacheable' do
      get collection_help_page_path(owner, collection, work, page)

      expect_edge_cacheable("c-#{collection.id},w-#{work.id},p-#{page.id}")
    end

    it 'uses the configured TTL' do
      allow(Settings.edge_cache).to receive(:ttl).and_return(42)

      get display_path

      expect(response.headers['Cache-Control']).to include('s-maxage=42')
    end

    it 'tags document set pages with the set and its collection' do
      docset_collection = create(:collection, :docset_enabled, owner_user_id: owner.id)
      docset_work = create(:work, collection: docset_collection, owner_user_id: owner.id)
      docset_page = create(:page, work: docset_work, position: 1)
      document_set = create(:document_set, :public, collection_id: docset_collection.id, owner_user_id: owner.id)
      document_set.works << docset_work

      get collection_display_page_path(owner, document_set, docset_work, docset_page)

      expect_edge_cacheable("d-#{document_set.id},c-#{docset_collection.id},w-#{docset_work.id},p-#{docset_page.id}")
    end
  end

  context 'with a restricted collection' do
    let(:collection) { create(:collection, :private, owner_user_id: owner.id) }

    it 'redirects anonymous visitors without cache headers' do
      get display_path

      expect(response).to have_http_status(:redirect)
      expect_not_edge_cacheable
    end

    it 'keeps the page private for the owner' do
      login_as owner

      get display_path

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
      expect(response.headers['Cache-Control']).to include('private')
    end
  end

  context 'with a signed-in user on a public collection' do
    it 'keeps the page private for a plain user' do
      login_as create(:unique_user)

      get display_path

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
      expect(response.headers['Cache-Control']).to include('private')
    end

    it 'keeps the page private for the owner' do
      login_as owner

      get display_path

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
    end
  end

  context 'with an anonymous visitor whose render may differ' do
    it 'keeps the page private when the request carries cookies' do
      get display_path, headers: { 'Cookie' => 'overview_layout_mode=horizontal' }

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
    end

    it 'keeps the page private for a non-default locale' do
      get display_path, headers: { 'Accept-Language' => 'es' }

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
    end

    it 'keeps the layoutless XHR render private' do
      get display_path, headers: { 'X-Requested-With' => 'XMLHttpRequest' }

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('<html')
      expect_not_edge_cacheable
    end

    it 'keeps the page private for iOS browsers, which get another image source' do
      user_agent = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 ' \
                   '(KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1'

      get display_path, headers: { 'User-Agent' => user_agent }

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
    end

    it 'keeps the page private when there is no collection to check' do
      allow_any_instance_of(DisplayController).to receive(:edge_cache_public).and_wrap_original do |original|
        original.call(collection: nil)
      end

      get display_path

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
    end

    it 'keeps the page private when it contains a CSRF-protected form' do
      allow_any_instance_of(ActionDispatch::Response).to receive(:body).and_wrap_original do |original|
        "#{original.call}<input type=\"hidden\" name=\"authenticity_token\" value=\"x\">"
      end

      get display_path

      expect(response).to have_http_status(:ok)
      expect_not_edge_cacheable
    end
  end

  it 'leaves actions that do not opt in private' do
    get collection_transcribe_page_path(owner, collection, work, page)

    expect_not_edge_cacheable
  end
end
