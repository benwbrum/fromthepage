require 'spec_helper'

RSpec.describe 'Gemini model support' do
  # Guards against upgrading a model without re-evaluating it. See the warning in lib/gemini/model_support.rb.
  describe 'configured models' do
    upgrade_warning = 'Read the warning in lib/gemini/model_support.rb and ' \
                      'https://github.com/benwbrum/fromthepage/issues/6139 before changing models.'

    {
      'AiTranscription::DEFAULT_MODEL' => AiTranscription::DEFAULT_MODEL,
      'AiWorkMetadata::DEFAULT_MODEL' => AiWorkMetadata::DEFAULT_MODEL,
      'AiWorkMetadata::SUBJECT_HEADING_MODEL' => AiWorkMetadata::SUBJECT_HEADING_MODEL,
      'SegmentationRun::MODEL' => SegmentationRun::MODEL
    }.each do |constant, model|
      it "lists #{constant} in VERSION_MAP" do
        expect(Gemini::ModelSupport::VERSION_MAP).to have_key(model),
          "#{constant} (#{model}) is not in Gemini::ModelSupport::VERSION_MAP, so it would be called on the v1 API " \
          "without its thinking configuration. #{upgrade_warning}"
      end
    end

    it 'uses a subject heading model that supports explicit context caching' do
      expect(Gemini::ModelSupport.explicit_cache?(AiWorkMetadata::SUBJECT_HEADING_MODEL)).to be(true),
        "AiWorkMetadata::SUBJECT_HEADING_MODEL (#{AiWorkMetadata::SUBJECT_HEADING_MODEL}) does not support explicit " \
        'context caching, so every subject heading request would resend the whole vocabulary at full price ' \
        "(about 12M input tokens per 100 works). #{upgrade_warning}"
    end
  end

  describe 'EXPLICIT_CACHE_MODELS' do
    it 'is its own list, so registering an API version does not claim caching support' do
      stub_const('Gemini::ModelSupport::VERSION_MAP', Gemini::ModelSupport::VERSION_MAP.merge('gemini-4-neon' => 'v1beta'))

      expect(Gemini::ModelSupport.explicit_cache?('gemini-4-neon')).to be(false)
    end

    it 'only lists models with a v1beta API version, where cachedContents lives' do
      Gemini::ModelSupport::EXPLICIT_CACHE_MODELS.each do |model|
        expect(Gemini::ModelSupport::VERSION_MAP[model]).to eq('v1beta'), "#{model} needs a v1beta entry in VERSION_MAP"
      end
    end
  end

  describe '.explicit_cache?' do
    it 'is true for the Gemini 3 models we use and false for others' do
      expect(Gemini::ModelSupport.explicit_cache?('gemini-3.6-flash')).to be(true)
      expect(Gemini::ModelSupport.explicit_cache?('gemini-4-neon')).to be(false)
      expect(Gemini::ModelSupport.explicit_cache?(nil)).to be(false)
    end
  end

  describe AiTranscription::Lib::Gemini::TranscribeHandler do
    it 'uses v1beta for gemini-3-flash-preview' do
      handler = described_class.new(
        prompt: 'Test prompt',
        model: 'gemini-3-flash-preview',
        image_url: 'http://example.com/image.jpg'
      )

      allow(handler).to receive(:api_key).and_return('fake-key')
      allow(::Gemini).to receive(:new).and_return(double('gemini-client'))

      handler.send(:client)

      expect(::Gemini).to have_received(:new).with(
        hash_including(
          credentials: hash_including(version: 'v1beta'),
          options: hash_including(model: 'gemini-3-flash-preview')
        )
      )
    end
  end

  describe Gemini::TextTranscriber do
    it 'uses v1beta for gemini-3-flash-preview' do
      allow(ENV).to receive(:[]).with('GEMINI_API_KEY').and_return('fake-key')
      allow(described_class).to receive(:fetch_and_encode_image).and_return('fake-image-data')
      allow(described_class).to receive(:default_prompt).and_return('prompt')

      client = double('gemini-client', stream_generate_content: [])
      allow(::Gemini).to receive(:new).and_return(client)

      described_class.transcribe_image('http://example.com/image.jpg', model: 'gemini-3-flash-preview')

      expect(::Gemini).to have_received(:new).with(
        hash_including(
          credentials: hash_including(version: 'v1beta'),
          options: hash_including(model: 'gemini-3-flash-preview')
        )
      )
    end

    %w[
      gemini-3.1-pro-preview
      gemini-3-flash-preview
      gemini-3.5-flash
      gemini-3.6-flash
      gemini-3.7-flash
    ].each do |model|
      it "includes thought summaries in requests to #{model}" do
        allow(ENV).to receive(:[]).with('GEMINI_API_KEY').and_return('fake-key')
        allow(described_class).to receive(:fetch_and_encode_image).and_return('fake-image-data')

        client = double('gemini-client', stream_generate_content: [])
        allow(::Gemini).to receive(:new).and_return(client)

        described_class.transcribe_image('http://example.com/image.jpg', prompt: 'Transcribe', model: model)

        expect(client).to have_received(:stream_generate_content).with(
          hash_including(generation_config: { thinking_config: { include_thoughts: true } })
        )
      end
    end
  end
end
