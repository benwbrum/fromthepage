require 'spec_helper'

describe Segmentation::Lib::Gemini::SegmentHandler do
  subject(:handler) { described_class.new(parts: parts, model: 'gemini-3.7-flash', thinking_level: 'medium') }

  let(:parts) { [{ text: "# 1\n\nDear Sir\n" }, { text: 'Find the items.' }] }
  let(:response) do
    {
      'candidates' => [{ 'finishReason' => 'STOP', 'content' => { 'parts' => [
        { 'text' => 'Page 1 opens a letter.', 'thought' => true },
        { 'text' => '{"items": [{"first_page": 1, "title": "Letter"}]}' }
      ] } }],
      'usageMetadata' => { 'promptTokenCount' => 100, 'candidatesTokenCount' => 12, 'thoughtsTokenCount' => 40, 'totalTokenCount' => 152 }
    }
  end
  let(:client) { double('Gemini client') }

  before do
    allow(handler).to receive(:client).and_return(client)
    allow(handler).to receive(:sleep)
  end

  it 'sends the parts as one user message, asking for JSON at the given thinking level' do
    expect(client).to receive(:generate_content).with({
      contents: [{ role: 'user', parts: parts }],
      generation_config: { response_mime_type: 'application/json',
                           thinking_config: { include_thoughts: true, thinking_level: 'medium' } }
    }).and_return(response)

    handler.perform
  end

  it 'returns the answer without the thoughts, and the usage with the finish reason' do
    allow(client).to receive(:generate_content).and_return(response)

    expect(handler.perform).to eq([
      '{"items": [{"first_page": 1, "title": "Letter"}]}',
      { prompt_token_count: 100, candidates_token_count: 12, thoughts_token_count: 40, total_token_count: 152, finish_reason: 'STOP' }
    ])
  end

  it 'raises an incomplete response, with its usage, when Gemini stops early' do
    response['candidates'][0]['finishReason'] = 'MAX_TOKENS'
    allow(client).to receive(:generate_content).and_return(response)

    expect { handler.perform }.to raise_error(described_class::IncompleteResponse, /MAX_TOKENS/) { |e|
      expect(e.usage).to include(finish_reason: 'MAX_TOKENS', thoughts_token_count: 40)
    }
  end

  it 'retries busy and rate-limited responses with backoff' do
    calls = 0
    allow(client).to receive(:generate_content) do
      calls += 1
      raise Faraday::TooManyRequestsError.new('429', { status: 429 }) if calls == 1
      raise StandardError, 'the server responded with status 503' if calls == 2

      response
    end

    expect(handler.perform.first).to include('Letter')
    expect(handler).to have_received(:sleep).with(10).ordered
    expect(handler).to have_received(:sleep).with(20).ordered
  end

  it 'gives up after the last retry' do
    allow(client).to receive(:generate_content).and_raise(StandardError, 'the server responded with status 503')

    expect { handler.perform }.to raise_error(StandardError, /503/)
    expect(client).to have_received(:generate_content).exactly(described_class::MAX_RETRY + 1).times
  end

  it 'does not retry other errors' do
    allow(client).to receive(:generate_content).and_raise(Faraday::BadRequestError.new('400', { status: 400 }))

    expect { handler.perform }.to raise_error(Faraday::BadRequestError)
    expect(client).to have_received(:generate_content).once
  end

  it 'reads the status from a gemini-ai request error' do
    wrapped = double('Faraday error', response: { status: 502 })
    error = ::Gemini::Errors::RequestError.new('the server responded with status 502', request: wrapped, payload: {})

    expect(described_class.http_status(error)).to eq(502)
  end

  it 'sets a long request timeout on its client' do
    allow(handler).to receive(:client).and_call_original
    stub_const('ENV', ENV.to_h.merge('GEMINI_API_KEY' => 'redacted'))

    expect(::Gemini).to receive(:new).with(hash_including(options: { model: 'gemini-3.7-flash', connection: { request: { timeout: described_class::TIMEOUT } } }))
    handler.send(:client)
  end
end
