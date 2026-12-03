require 'spec_helper'

# The F/OSS release (`main`) has no Elasticsearch search. Search uses the
# built-in database search (SearchAttempt) and nothing may talk to an
# Elasticsearch server. This guards against a development -> main sync
# bringing Elasticsearch search back.
describe 'Elasticsearch on the F/OSS release' do
  let(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }

  it 'is switched off regardless of ENV' do
    expect(ELASTIC_ENABLED).to be(false)
  end

  it 'routes to none of the Elasticsearch search actions' do
    route_targets = Rails.application.routes.routes.map { |route| [route.defaults[:controller], route.defaults[:action]] }

    expect(route_targets).not_to include(['collection', 'search'])
    expect(route_targets).not_to include(['work', 'search'])
    expect(route_targets).not_to include(['user', 'search'])
  end

  it 'has no Elasticsearch search interactor or sync jobs' do
    expect(defined?(Elasticsearch::MultiQuery)).to be_nil
    expect(defined?(Elasticsearch::Collection::SyncJob)).to be_nil
    expect(defined?(Elasticsearch::CleanOrphanedRecordsJob)).to be_nil
  end

  it 'does not schedule an Elasticsearch cleanup job' do
    recurring = Rails.root.join('config/recurring.yml').read

    expect(recurring).not_to include('Elasticsearch')
  end

  it 'queues no job when a collection becomes private' do
    expect do
      Collection::Update.new(
        collection: collection,
        collection_params: { visibility: 'private' },
        user: owner
      ).call
    end.not_to have_enqueued_job

    expect(collection.reload).to be_visibility_private
  end

  it 'shows the database search forms on the collection page' do
    get collection_path(owner, collection)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(%(action="#{search_attempt_index_path}"))
  end

  it 'searches the landing page with the database search' do
    get landing_page_path, params: { search: collection.title }, as: :turbo_stream

    expect(response).to have_http_status(:ok)
    expect(assigns(:search_results)).to include(collection)
  end
end
