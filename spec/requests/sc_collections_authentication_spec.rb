require 'spec_helper'

# SEC-11: these actions make the server fetch a URL from the request
describe 'IIIF import without signing in' do
  let(:manifest_url) { 'https://example.com/manifest.json' }

  it 'redirects to the dashboard without fetching anything' do
    expect(SafeHttp).not_to receive(:get)

    [
      -> { get sc_collections_import_path, params: { at_id: manifest_url } },
      -> { post sc_collections_import_path, params: { at_id: manifest_url } },
      -> { get sc_collections_explore_manifest_path, params: { at_id: manifest_url } },
      -> { get sc_collections_explore_collection_path, params: { at_id: manifest_url } },
      -> { post sc_collections_import_cdm_path, params: { cdm_url: 'https://example.com/digital/collection/a/id/1' } }
    ].each do |request|
      request.call

      expect(response).to redirect_to(dashboard_path)
    end
  end
end
