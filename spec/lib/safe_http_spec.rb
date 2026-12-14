require 'spec_helper'
require 'safe_http'

describe SafeHttp do
  let(:public_ip) { '93.184.215.14' }
  let(:url) { 'https://iiif.example.org/manifest.json' }

  def resolve_to(addresses)
    allow(described_class).to receive(:resolve) { |hostname| addresses.fetch(hostname) }
  end

  before { resolve_to('iiif.example.org' => [public_ip]) }

  describe '.blocked?' do
    it 'blocks private, loopback, link-local and reserved addresses' do
      [
        '0.0.0.0', '10.1.2.3', '100.64.0.1', '127.0.0.1', '127.8.8.8', '169.254.169.254', '172.16.0.1',
        '172.31.255.255', '192.168.1.1', '224.0.0.1', '255.255.255.255', '::', '::1', '::ffff:127.0.0.1',
        '::ffff:8.8.8.8', '64:ff9b::7f00:1', '2002:7f00:1::', 'fc00::1', 'fd00:ec2::254', 'fe80::1', 'fe80::1%eth0'
      ].each { |address| expect(described_class.blocked?(address)).to be(true), address }
    end

    it 'allows public addresses' do
      ['8.8.8.8', '93.184.215.14', '172.15.0.1', '172.32.0.1', '192.167.1.1', '2606:4700::1111'].each do |address|
        expect(described_class.blocked?(address)).to be(false), address
      end
    end
  end

  describe '.get' do
    it 'returns the body' do
      stub_request(:get, url).to_return(body: '{"id":"ok"}')

      expect(described_class.get(url)).to eq('{"id":"ok"}')
    end

    it 'sends the given headers' do
      stub_request(:get, url)
      described_class.get(url, headers: { 'User-Agent' => 'Test' })

      expect(a_request(:get, url).with(headers: { 'User-Agent' => 'Test' })).to have_been_made
    end

    it 'connects to the address it checked' do
      stub_request(:get, url)
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |http| expect(http).to receive(:ipaddr=).with(public_ip).and_call_original }
      end

      described_class.get(url)
      expect(described_class).to have_received(:resolve).once
    end

    # A proxy would look the host up again itself, so the checked address wouldn't be the one used
    it 'ignores http_proxy and https_proxy' do
      stub_request(:get, url).to_return(body: 'direct')
      connections = []
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap { |http| connections << http }
      end

      proxy_vars = ['http_proxy', 'https_proxy', 'HTTP_PROXY', 'HTTPS_PROXY']
      saved = ENV.to_h.slice(*proxy_vars)
      begin
        proxy_vars.each { |name| ENV[name] = 'http://proxy.example.org:3128' }
        expect(described_class.get(url)).to eq('direct')
        # proxy? reads the environment when first called, so check it while the variables are set
        expect(connections.map(&:proxy?)).to eq([false])
      ensure
        proxy_vars.each { |name| ENV[name] = saved[name] }
      end
    end

    it 'tries the next address when one refuses the connection' do
      resolve_to('iiif.example.org' => ['2606:4700::1111', public_ip])
      stub_request(:get, url).to_return(body: 'ok')
      attempts = 0
      allow(Net::HTTP).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap do |http|
          attempts += 1
          allow(http).to receive(:start).and_raise(Errno::ENETUNREACH) if attempts == 1
        end
      end

      expect(described_class.get(url)).to eq('ok')
      expect(attempts).to eq(2)
    end

    it 'does not request a host that resolves to a private address' do
      [['10.0.0.5'], [public_ip, '127.0.0.1'], []].each do |addresses|
        resolve_to('iiif.example.org' => addresses)

        expect { described_class.get(url) }
          .to raise_error(described_class::BlockedHostError, 'Requests to iiif.example.org are not allowed')
      end
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'blocks internal addresses however they are written' do
      allow(described_class).to receive(:resolve).and_call_original

      [
        'http://127.0.0.1:9200/', 'http://localhost:9200/', 'http://2130706433/', 'http://0x7f.1/', 'http://127.1/',
        'http://[::1]/', 'http://[::ffff:127.0.0.1]/', 'http://169.254.169.254/latest/meta-data/'
      ].each do |internal_url|
        expect { described_class.get(internal_url) }.to raise_error(described_class::BlockedHostError), internal_url
      end
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'follows redirects, relative ones included' do
      stub_request(:get, url).to_return(status: 302, headers: { 'Location' => '/moved.json' })
      stub_request(:get, 'https://iiif.example.org/moved.json').to_return(body: 'moved')

      expect(described_class.get(url)).to eq('moved')
    end

    it 'checks the host again after a redirect' do
      resolve_to('iiif.example.org' => [public_ip], 'internal.example.org' => ['192.168.0.10'])
      stub_request(:get, url).to_return(status: 302, headers: { 'Location' => 'http://internal.example.org/' })

      expect { described_class.get(url) }.to raise_error(described_class::BlockedHostError)
      expect(a_request(:get, 'http://internal.example.org/')).not_to have_been_made
    end

    it 'does not follow a redirect to another scheme' do
      stub_request(:get, url).to_return(status: 302, headers: { 'Location' => 'file:///etc/passwd' })

      expect { described_class.get(url) }.to raise_error(ArgumentError, 'URL must use HTTP or HTTPS')
    end

    it 'gives up after too many redirects' do
      stub_request(:get, url).to_return(status: 302, headers: { 'Location' => url })

      expect { described_class.get(url) }.to raise_error(ArgumentError, 'Too many HTTP redirects')
      expect(a_request(:get, url)).to have_been_made.times(described_class::MAX_REDIRECTS + 1)
    end

    it 'raises the same error as URI#open for an error status' do
      stub_request(:get, url).to_return(status: [503, 'Service Unavailable'])

      expect { described_class.get(url) }.to raise_error(OpenURI::HTTPError, '503 Service Unavailable') do |error|
        expect(error.io.status).to eq(['503', 'Service Unavailable'])
      end
    end

    it 'raises for a redirect without a location' do
      stub_request(:get, url).to_return(status: [302, 'Found'])

      expect { described_class.get(url) }.to raise_error(OpenURI::HTTPError, '302 Found')
    end

    it 'stops reading a response that is too large' do
      stub_const('SafeHttp::MAX_BYTES', 10)
      stub_request(:get, url).to_return(body: 'a' * 11)

      expect { described_class.get(url) }.to raise_error(described_class::ResponseTooLargeError)
    end

    it "uses the response's charset" do
      stub_request(:get, url).to_return(body: "caf\xE9".b, headers: { 'Content-Type' => 'application/json; charset=ISO-8859-1' })
      expect(described_class.get(url).encode('UTF-8')).to eq('café')

      stub_request(:get, url).to_return(body: 'café', headers: { 'Content-Type' => 'text/plain' })
      expect(described_class.get(url)).to eq('café')

      stub_request(:get, url).to_return(body: 'x', headers: { 'Content-Type' => 'text/plain; charset=nonsense' })
      expect(described_class.get(url).encoding).to eq(Encoding::BINARY)
    end

    it 'rejects URLs that are not HTTP' do
      ['file:///etc/passwd', 'ftp://example.org/', 'manifest.json', 'http:///path'].each do |bad_url|
        expect { described_class.get(bad_url) }.to raise_error(ArgumentError, 'URL must use HTTP or HTTPS')
      end
    end
  end

  describe 'trusted hosts' do
    let(:internal_url) { 'http://images.internal/manifest.json' }

    before do
      resolve_to('images.internal' => ['10.0.0.5'], 'localhost' => ['127.0.0.1'])
      stub_request(:get, internal_url).to_return(body: 'internal')
      stub_request(:get, 'http://localhost:3000/image.jpg').to_return(body: 'image')
    end

    it 'allows internal hosts listed in OUTBOUND_ALLOWED_HOSTS' do
      expect { described_class.get(internal_url) }.to raise_error(described_class::BlockedHostError)

      allow(Settings.outbound_http).to receive(:allowed_hosts).and_return('other.internal, Images.Internal')
      expect(described_class.get(internal_url)).to eq('internal')
    end

    it "allows this app's own host and port only when asked to" do
      own_url = 'http://localhost:3000/image.jpg'

      expect { described_class.get(own_url) }.to raise_error(described_class::BlockedHostError)
      expect(described_class.get(own_url, allow_own_host: true)).to eq('image')
      expect { described_class.get('http://localhost:9200/', allow_own_host: true) }
        .to raise_error(described_class::BlockedHostError)
    end
  end
end
