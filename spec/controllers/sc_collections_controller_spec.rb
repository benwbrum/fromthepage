require 'spec_helper'

describe ScCollectionsController, type: :controller do
  describe 'v2 manifest requests' do
    let(:manifest_url) { 'https://example.com/iiif/manifest' }
    let(:owner) { instance_double(User, id: 11) }
    let(:preview_store) { ActiveSupport::Cache::MemoryStore.new }

    before do
      allow(controller).to receive(:user_signed_in?).and_return(true)
      allow(controller).to receive(:current_user).and_return(owner)
      allow(Rails).to receive(:cache).and_return(preview_store)
    end

    let(:manifest_json) do
      {
        '@context' => 'http://iiif.io/api/presentation/2/context.json',
        '@id' => manifest_url,
        '@type' => 'sc:Manifest',
        'label' => 'Test manifest',
        'sequences' => []
      }.to_json
    end
    let!(:manifest_request) do
      stub_request(:get, manifest_url)
        .to_return(status: 200, body: manifest_json)
        .then.to_return(status: 403)
    end

    it 'previews a manifest with one request' do
      allow(controller).to receive(:params).and_return(at_id: manifest_url)
      expect(controller).to receive(:render).with('explore_manifest', at_id: manifest_url)

      controller.import

      expect(assigns(:sc_manifest).label).to eq('Test manifest')
      expect(assigns(:manifest_preview_token)).to be_present
      expect(manifest_request).to have_been_requested.once
    end

    it 'explores a manifest with one request' do
      allow(controller).to receive(:params).and_return(at_id: manifest_url)
      allow(controller).to receive(:set_collection)

      controller.explore_manifest

      expect(assigns(:sc_manifest).label).to eq('Test manifest')
      expect(assigns(:manifest_preview_token)).to be_present
      expect(manifest_request).to have_been_requested.once
    end

    it 'previews without a cache token when caching is disabled' do
      allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::NullStore.new)
      allow(controller).to receive(:params).and_return(at_id: manifest_url)
      expect(controller).to receive(:render).with('explore_manifest', at_id: manifest_url)

      controller.import

      expect(assigns(:manifest_preview_token)).to be_nil
    end

    it 'converts a manifest with one request when there is no preview token' do
      collection = instance_double(Collection, owner: owner, text_entry?: false)
      work = instance_double(Work)
      allow(controller).to receive(:params).and_return(at_id: manifest_url, sc_manifest: { collection_id: '42' })
      allow(Collection).to receive(:find_by).with(id: '42').and_return(collection)
      allow(ScManifest).to receive(:new).and_wrap_original do |original|
        manifest = original.call
        expect(manifest).to receive(:convert_with_collection).with(owner, collection, nil, false).and_return(work)
        manifest
      end
      allow(controller).to receive(:describe_collection_work_path).with(owner, collection, work).and_return('/work')
      expect(controller).to receive(:redirect_to).with('/work')

      controller.convert_manifest

      expect(assigns(:sc_manifest).label).to eq('Test manifest')
      expect(manifest_request).to have_been_requested.once
    end

    describe 'confirming a preview from a separate request' do
      let(:preview_controller) { described_class.new }
      let(:confirmation_params) do
        {
          at_id: manifest_url,
          manifest_preview_token: preview_controller.view_assigns.fetch('manifest_preview_token'),
          sc_manifest: { collection_id: '42' }
        }
      end

      before do
        allow(preview_controller).to receive(:user_signed_in?).and_return(true)
        allow(preview_controller).to receive(:current_user).and_return(owner)
        allow(preview_controller).to receive(:params).and_return(at_id: manifest_url)
        allow(preview_controller).to receive(:render)
        preview_controller.import
        allow(controller).to receive(:params).and_return(confirmation_params)
      end

      it 'converts the reviewed manifest without a second GET' do
        collection = instance_double(Collection, owner: owner, text_entry?: false)
        work = instance_double(Work)
        allow(Collection).to receive(:find_by).with(id: '42').and_return(collection)
        allow(ScManifest).to receive(:new).and_wrap_original do |original|
          manifest = original.call
          expect(manifest).to receive(:convert_with_collection).with(owner, collection, nil, false).and_return(work)
          manifest
        end
        allow(controller).to receive(:describe_collection_work_path).with(owner, collection, work).and_return('/work')
        expect(controller).to receive(:redirect_to).with('/work')

        controller.convert_manifest

        expect(assigns(:sc_manifest).label).to eq('Test manifest')
        expect(manifest_request).to have_been_requested.once
      end

      shared_examples 'a rejected preview' do
        it 'asks for a new preview without another GET' do
          messages = {}
          allow(controller).to receive(:flash).and_return(messages)
          allow(controller).to receive(:t).with('.manifest_preview_expired').and_return('Open the preview again')
          allow(controller).to receive(:dashboard_owner_path).and_return('/owner')
          expect(controller).to receive(:redirect_to).with('/owner')
          expect(IiifHttp).not_to receive(:fetch)

          controller.convert_manifest

          expect(messages[:error]).to eq('Open the preview again')
        end
      end

      context 'when the cache entry is gone' do
        before { preview_store.clear }

        include_examples 'a rejected preview'
      end

      context 'when another user submits the token' do
        before { allow(controller).to receive(:current_user).and_return(instance_double(User, id: 12)) }

        include_examples 'a rejected preview'
      end

      context 'when the submitted URL differs from the preview' do
        before { confirmation_params[:at_id] = 'https://example.com/iiif/other' }

        include_examples 'a rejected preview'
      end
    end
  end

  describe '#fetch_manifest' do
    let(:controller) { ScCollectionsController.new }
    let(:manifest_url) { 'https://texashistory.unt.edu/ark:/67531/metapth1741604/manifest/' }
    let(:mock_manifest_content) { '{"@context": "http://iiif.io/api/presentation/2/context.json", "@type": "sc:Manifest"}' }

    before do
      controller.instance_variable_set(:@raw_manifest, nil)
      allow(IiifHttp).to receive(:sleep)
    end

    it 'fetches manifest with custom headers for SSL compatibility' do
      stub_request(:get, manifest_url).to_return(body: mock_manifest_content)

      result = controller.send(:fetch_manifest, manifest_url)

      expect(result).to eq(mock_manifest_content)
      expect(
        a_request(:get, manifest_url)
          .with(headers: { 'Accept-Encoding' => 'identity', 'User-Agent' => 'FromThePage-IIIF/1.0', 'Connection' => 'close' })
      ).to have_been_made.once
    end

    it 'rejects non-HTTP URLs before opening them' do
      expect { controller.send(:fetch_manifest, '|touch /tmp/pwned') }.to raise_error(URI::InvalidURIError)
      expect { controller.send(:fetch_manifest, 'file:///etc/passwd') }
        .to raise_error(ArgumentError, 'manifest URL must use HTTP or HTTPS')
    end

    it 'caches manifest content to avoid repeated requests' do
      allow(SafeHttp).to receive(:get).and_return(mock_manifest_content)

      # First call
      result1 = controller.send(:fetch_manifest, manifest_url)
      # Second call
      result2 = controller.send(:fetch_manifest, manifest_url)

      expect(result1).to eq(mock_manifest_content)
      expect(result2).to eq(mock_manifest_content)
      expect(SafeHttp).to have_received(:get).once
    end

    it 'retries on SSL errors' do
      call_count = 0
      allow(SafeHttp).to receive(:get) do
        call_count += 1
        raise OpenSSL::SSL::SSLError.new('SSL_read: unexpected eof while reading') if call_count <= 1

        mock_manifest_content
      end

      result = controller.send(:fetch_manifest, manifest_url)
      expect(result).to eq(mock_manifest_content)
      expect(SafeHttp).to have_received(:get).twice
    end

    it 'retries on EOF errors' do
      call_count = 0
      allow(SafeHttp).to receive(:get) do
        call_count += 1
        raise EOFError.new('unexpected end of file') if call_count <= 1

        mock_manifest_content
      end

      result = controller.send(:fetch_manifest, manifest_url)
      expect(result).to eq(mock_manifest_content)
      expect(SafeHttp).to have_received(:get).twice
    end

    it 'raises error after the last failed attempt' do
      allow(SafeHttp).to receive(:get).and_raise(OpenSSL::SSL::SSLError.new('SSL_read: unexpected eof while reading'))

      expect do
        controller.send(:fetch_manifest, manifest_url)
      end.to raise_error(OpenSSL::SSL::SSLError)

      expect(SafeHttp).to have_received(:get).exactly(IiifHttp::ATTEMPTS).times
    end

    it 'does not retry on other types of errors' do
      allow(SafeHttp).to receive(:get).and_raise(StandardError.new('Some other error'))

      expect do
        controller.send(:fetch_manifest, manifest_url)
      end.to raise_error(StandardError, 'Some other error')

      expect(SafeHttp).to have_received(:get).once
    end

    it 'sets OpenSSL flag to ignore unexpected EOF when available' do
      # Mock the DEFAULT_PARAMS hash to track changes first
      default_params = { options: 0 }
      stub_const('OpenSSL::SSL::SSLContext::DEFAULT_PARAMS', default_params)

      # Mock OP_IGNORE_UNEXPECTED_EOF constant
      stub_const('OpenSSL::SSL::OP_IGNORE_UNEXPECTED_EOF', 0x80000)

      # Mock the OpenSSL constant check - allow it to be called with different arguments
      allow(OpenSSL::SSL).to receive(:const_defined?).and_call_original
      allow(OpenSSL::SSL).to receive(:const_defined?).with(:OP_IGNORE_UNEXPECTED_EOF).and_return(true)

      allow(SafeHttp).to receive(:get).and_return(mock_manifest_content)

      controller.send(:fetch_manifest, manifest_url)

      # Verify the flag was set
      expect(default_params[:options] & OpenSSL::SSL::OP_IGNORE_UNEXPECTED_EOF).to eq(OpenSSL::SSL::OP_IGNORE_UNEXPECTED_EOF)
    end

    it 'does not set OpenSSL flag when not available' do
      # Mock the DEFAULT_PARAMS hash
      default_params = { options: 0 }
      stub_const('OpenSSL::SSL::SSLContext::DEFAULT_PARAMS', default_params)

      # Mock the OpenSSL constant check to return false - allow other calls too
      allow(OpenSSL::SSL).to receive(:const_defined?).and_call_original
      allow(OpenSSL::SSL).to receive(:const_defined?).with(:OP_IGNORE_UNEXPECTED_EOF).and_return(false)

      allow(SafeHttp).to receive(:get).and_return(mock_manifest_content)

      controller.send(:fetch_manifest, manifest_url)

      # Verify the flag was not modified
      expect(default_params[:options]).to eq(0)
    end
  end
end
