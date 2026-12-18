# Stubbed requests and cassettes don't need DNS, but SafeHttp looks the host up before it
# connects. Fall back to a public address, so those specs also pass offline and for hosts
# that no longer exist.
RSpec.configure do |config|
  config.before do
    allow(SafeHttp).to receive(:resolve).and_wrap_original do |original, hostname|
      original.call(hostname)
    rescue SocketError
      ['93.184.215.14']
    end
  end
end
