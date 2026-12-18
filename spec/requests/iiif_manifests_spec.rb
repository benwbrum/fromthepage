require 'spec_helper'

describe 'IIIF Manifests API' do
  fixtures [:collections]

  let(:owner) { create(:user, owner: true) }

  it 'returns JSON' do
    get iiif_manifest_path(1)
    expect(response.content_type).to eq("application/json; charset=utf-8")
  end

  it "returns a URL with the corresponding ID" do
    get iiif_manifest_path(1)
    json = JSON.parse(response.body)
    expect(json['within']['@id']).to eql("http://www.example.com/iiif/collection/cs-pierce")
  end

  context 'with a cached manifest' do
    include ActiveSupport::Testing::TimeHelpers

    let(:work) { create(:work, :with_pages, collection: collections(:collection_1), author: 'Example A') }
    let(:path) { iiif_manifest_path(work.id) }

    before do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new)
      get path
      expect(JSON.parse(response.body)['metadata']).to include('label' => 'Author', 'value' => 'Example A')
    end

    it 'refreshes cached JSON after a metadata-only edit' do
      work.update!(author: 'Example B')
      get path

      expect(JSON.parse(response.body)['metadata']).to include('label' => 'Author', 'value' => 'Example B')
    end

    it 'advances Last-Modified when metadata is removed without editing a page' do
      travel_to(2.seconds.from_now) { get path }
      previous = response.headers.fetch('Last-Modified')
      travel_to(3.seconds.from_now) { work.update!(author: nil) }
      travel_to(4.seconds.from_now) { get path, headers: { 'If-Modified-Since' => previous } }

      expect(response).to have_http_status(:ok)
      expect(response.headers['Last-Modified']).to eq(work.updated_at.httpdate)
      expect(JSON.parse(response.body)['metadata']).not_to include(a_hash_including('label' => 'Author'))
    end

    it 'distinguishes two edits within the same second' do
      time = 2.seconds.from_now.change(usec: 100_000)
      travel_to(time, with_usec: true) do
        work.update!(author: 'Example B')
        get path
      end
      expect(response.headers['Last-Modified']).to be_nil
      etag = response.headers.fetch('ETag')

      travel_to(time + 0.1.seconds, with_usec: true) do
        work.update!(author: 'Example C')
        get path, headers: { 'If-None-Match' => etag }
      end

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['metadata']).to include('label' => 'Author', 'value' => 'Example C')
    end

    it 'refreshes dc:source when the linked IIIF manifest changes' do
      source = create(:sc_manifest, work: work, at_id: 'https://example.org/old')
      get path
      source.update!(at_id: 'https://example.org/new')
      get path, headers: { 'If-None-Match' => response.headers.fetch('ETag') }

      expect(response).to have_http_status(:ok)
      dc_source = JSON.parse(response.body)['metadata'].find { |field| field['label'] == 'dc:source' }
      expect(dc_source['value']).to include(source.at_id)
    end

    it 'revalidates the manifest and only returns 304 while the metadata is unchanged' do
      headers = { 'If-None-Match' => response.headers['ETag'] }
      get path, headers: headers
      expect(response).to have_http_status(:not_modified)

      work.update!(author: 'Example B')
      get path, headers: headers
      expect(response).to have_http_status(:ok)
      expect(response.headers['Cache-Control']).to include('no-cache')
      expect(JSON.parse(response.body)['metadata']).to include('label' => 'Author', 'value' => 'Example B')
    end
  end

  it 'blocks access to private collections without API access' do
    collection = create(:collection, :private, owner_user_id: owner.id)
    work = create(:work, collection: collection, owner_user_id: owner.id)

    get iiif_manifest_path(work.id)

    expect(response).to have_http_status(:forbidden)
    expect(response.body).to eq('This collection is private.  The collection owner must enable API access to it or make it public for it to appear.')
  end
end
