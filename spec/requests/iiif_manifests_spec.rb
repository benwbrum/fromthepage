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

    it 'does not use a page timestamp to validate a metadata-only edit' do
      page_time = work.pages.maximum(:updated_at).httpdate
      work.update!(author: nil)
      get path, headers: { 'If-Modified-Since' => page_time }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)['metadata']).not_to include(a_hash_including('label' => 'Author'))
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
