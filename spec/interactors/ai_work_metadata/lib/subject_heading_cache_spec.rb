require 'spec_helper'

describe AiWorkMetadata::Lib::SubjectHeadingCache do
  include ActiveSupport::Testing::TimeHelpers

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:field) { create(:transcription_field, :as_metadata, label: 'Subject', input_type: 'subject_headings', collection: collection) }
  let!(:run) { AiWorkMetadataRun.create!(collection: collection, kind: 'all', started_at: Time.current) }

  let(:model) { 'gemini-3.6-flash' }
  let(:system_instruction) { "VOCABULARY\n" + ('H0001 Murder' * 2_000) }
  let(:expire_time) { 1.hour.from_now.utc.iso8601 }
  let(:cache_url) { %r{\Ahttps://generativelanguage\.googleapis\.com/v1beta/cachedContents\?} }

  let!(:create_request) do
    stub_request(:post, cache_url)
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { name: 'cachedContents/first', expireTime: expire_time }.to_json)
  end

  subject(:cache) { described_class.new(run: run, field: field, model: model, system_instruction: system_instruction) }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('GEMINI_API_KEY').and_return('fake-key')
  end

  it 'creates a cache of the system instruction and records it on the run' do
    expect(cache.name).to eq('cachedContents/first')

    expect(a_request(:post, cache_url).with { |request|
      body = JSON.parse(request.body)
      body['model'] == "models/#{model}" && body['ttl'] == '3600s' &&
        body.dig('systemInstruction', 'parts', 0, 'text') == system_instruction
    }).to have_been_made.once
    entry = run.reload.subject_heading_caches[field.id.to_s]
    expect(entry).to include('name' => 'cachedContents/first', 'model' => model,
                             'digest' => Digest::SHA256.hexdigest(system_instruction))
  end

  it 'reuses the recorded cache for later works' do
    cache.name

    other = described_class.new(run: AiWorkMetadataRun.find(run.id), field: field, model: model, system_instruction: system_instruction)
    expect(other.name).to eq('cachedContents/first')
    expect(create_request).to have_been_made.once
  end

  it 'creates a new cache when the system instruction changes' do
    cache.name
    stub_request(:post, cache_url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                                             body: { name: 'cachedContents/second', expireTime: expire_time }.to_json)

    changed = described_class.new(run: run, field: field, model: model, system_instruction: "#{system_instruction} more")
    expect(changed.name).to eq('cachedContents/second')
  end

  it 'replaces a cache that is about to expire' do
    run.update!(subject_heading_caches: { field.id.to_s => {
      'name' => 'cachedContents/old', 'model' => model, 'digest' => Digest::SHA256.hexdigest(system_instruction),
      'expires_at' => 5.minutes.from_now.iso8601
    } })

    expect(cache.name).to eq('cachedContents/first')
    expect(run.reload.subject_heading_caches[field.id.to_s]['retired'])
      .to eq([{ 'name' => 'cachedContents/old', 'model' => model }])
  end

  it 'falls back to inline instructions for models without explicit caching' do
    gemini4 = described_class.new(run: run, field: field, model: 'gemini-4-neon', system_instruction: system_instruction)

    expect(gemini4.name).to be_nil
    expect(create_request).not_to have_been_made
  end

  it 'does not try to cache a short system instruction' do
    short = described_class.new(run: run, field: field, model: model, system_instruction: 'Short vocabulary')

    expect(short.name).to be_nil
    expect(create_request).not_to have_been_made
  end

  context 'when Gemini refuses to create the cache' do
    before { stub_request(:post, cache_url).to_return(status: 400, body: '{"error":{"message":"bad"}}') }

    it 'returns nil and waits before trying again' do
      expect(cache.name).to be_nil
      expect(run.reload.subject_heading_caches[field.id.to_s]).to include('failed_at')

      expect(described_class.new(run: run, field: field, model: model, system_instruction: system_instruction).name).to be_nil
      expect(a_request(:post, cache_url)).to have_been_made.once
    end

    it 'tries again after the wait' do
      cache.name

      travel_to((described_class::RETRY_AFTER + 1.minute).from_now) do
        described_class.new(run: run, field: field, model: model, system_instruction: system_instruction).name
      end
      expect(a_request(:post, cache_url)).to have_been_made.twice
    end
  end

  it 'creates one cache when parallel jobs ask for it at the same time' do
    stub_request(:post, cache_url).to_return do
      sleep 0.5
      { status: 200, headers: { 'Content-Type' => 'application/json' },
        body: { name: 'cachedContents/shared', expireTime: expire_time }.to_json }
    end

    names = Array.new(2) do
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          described_class.new(run: AiWorkMetadataRun.find(run.id), field: field, model: model,
                              system_instruction: system_instruction).name
        end
      end
    end.map(&:value)

    expect(names).to eq(['cachedContents/shared'] * 2)
    expect(a_request(:post, cache_url)).to have_been_made.once
  end

  describe '#forget' do
    it 'drops the recorded cache so the next request creates a new one' do
      cache.name
      cache.forget('cachedContents/first')

      expect(run.reload.subject_heading_caches).to eq({})
    end

    it 'keeps a cache another job has already replaced' do
      cache.name
      cache.forget('cachedContents/older')

      expect(run.reload.subject_heading_caches[field.id.to_s]['name']).to eq('cachedContents/first')
    end

    it 'keeps the caches it replaced for cleanup' do
      run.update!(subject_heading_caches: { field.id.to_s => {
        'name' => 'cachedContents/first', 'model' => model, 'retired' => [{ 'name' => 'cachedContents/old', 'model' => model }]
      } })
      cache.forget('cachedContents/first')

      expect(run.reload.subject_heading_caches)
        .to eq(field.id.to_s => { 'retired' => [{ 'name' => 'cachedContents/old', 'model' => model }] })
    end
  end

  describe '.delete_all' do
    let!(:delete_request) do
      stub_request(:delete, %r{\Ahttps://generativelanguage\.googleapis\.com/v1beta/cachedContents/first\?})
        .to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })
    end

    it "deletes the run's caches and forgets them" do
      cache.name
      described_class.delete_all(run)

      expect(delete_request).to have_been_made.once
      expect(run.reload.subject_heading_caches).to eq({})
    end

    it 'deletes the caches it replaced too' do
      old_request = stub_request(:delete, %r{\Ahttps://generativelanguage\.googleapis\.com/v1beta/cachedContents/old\?})
                    .to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })
      run.update!(subject_heading_caches: { field.id.to_s => {
        'name' => 'cachedContents/first', 'model' => model, 'retired' => [{ 'name' => 'cachedContents/old', 'model' => model }]
      } })
      described_class.delete_all(run)

      expect(delete_request).to have_been_made.once
      expect(old_request).to have_been_made.once
      expect(run.reload.subject_heading_caches).to eq({})
    end

    it 'keeps the caches while a draft is still queued, as after a retry' do
      cache.name
      work = create(:work, collection: collection)
      create(:ai_work_metadata, work: work, ai_work_metadata_run: run, status: :new)
      described_class.delete_all(run)

      expect(delete_request).not_to have_been_made
      expect(run.reload.subject_heading_caches[field.id.to_s]['name']).to eq('cachedContents/first')
    end

    it 'forgets caches Gemini has already removed' do
      stub_request(:delete, %r{cachedContents/first}).to_return(status: 403, body: '{"error":{"message":"CachedContent not found"}}')
      cache.name

      expect { described_class.delete_all(run) }.not_to raise_error
      expect(run.reload.subject_heading_caches).to eq({})
    end
  end
end
