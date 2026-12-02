require 'spec_helper'

# The F/OSS release (`main`) must not call, queue or configure an LLM.
# Stored AI records (including Transkribus results) stay readable, so the
# read-only display routes are allowed; everything that generates is not.
# This guards against a development -> main sync bringing the features back.
describe 'LLM features on the F/OSS release' do
  let(:route_targets) do
    Rails.application.routes.routes.map { |route| [route.defaults[:controller], route.defaults[:action]] }
  end

  it 'routes to none of the removed AI controllers' do
    removed_controllers = [
      'admin/ai/dashboard',
      'admin/ai/errors',
      'admin/ai/suspicious_behaviors',
      'collection/ai_transcriptions',
      'collection/ai_work_metadata',
      'work/ai_transcriptions',
      'work/ai_work_metadata',
      'suspicious_behaviors',
      'transcribe/suspicious_behaviors'
    ]

    expect(route_targets.map(&:first) & removed_controllers).to be_empty
  end

  it 'routes to none of the removed AI actions' do
    expect(route_targets).not_to include(['page', 'create_ai_transcription'])
    expect(route_targets).not_to include(['display', 'generate_ai_text'])
  end

  it 'keeps the read-only displays of stored AI records' do
    expect(route_targets).to include(['display', 'ai_text'])
    expect(route_targets).to include(['work', 'ai_metadata'])
  end

  it 'does not load an LLM client library' do
    expect(defined?(OpenAI)).to be_nil
    expect(defined?(Gemini)).to be_nil
    expect(defined?(Anthropic)).to be_nil
  end
end
