require 'spec_helper'

describe AiWorkMetadata::Create do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection) }
  let!(:text_field) do
    create(:transcription_field, :as_metadata, :text_field,
           label: 'Title', collection: collection, position: 1, line_number: 1)
  end

  let(:user) { owner }
  let(:model) { nil }

  let(:result) do
    described_class.new(work: work, user: user, model: model).call
  end

  before do
    Current.user = user
  end

  it 'queues a new ai_work_metadata record' do
    expect(result.success?).to be_truthy
    expect(result.ai_work_metadata).to have_attributes(
      work_id: work.id,
      model: AiWorkMetadata::DEFAULT_MODEL,
      status: 'new'
    )
  end

  it 'builds a prompt referencing the metadata fields' do
    expect(result.ai_work_metadata.prompt).to include(text_field.id.to_s)
    expect(result.ai_work_metadata.generation_configuration.fetch('fields')).to include(a_hash_including('id' => text_field.id, 'label' => 'Title'))
  end

  context 'when a custom model is used' do
    let(:model) { 'gemini-3-flash-preview' }

    it 'uses the supplied model' do
      expect(result.success?).to be_truthy
      expect(result.ai_work_metadata.model).to eq(model)
    end
  end

  %w[claude-sonnet-4-6 gpt-4o unknown-model].each do |unsupported_model|
    context "when the requested model is #{unsupported_model}" do
      let(:model) { unsupported_model }

      it 'rejects the request without creating metadata records' do
        expect { result }.not_to change(AiWorkMetadata, :count)
        expect(result.success?).to be_falsey
        expect(result.full_errors.message).to eq('AI Draft Metadata generation only supports Gemini models')
      end
    end
  end

  %w[claude-sonnet-4-6 gpt-4o].each do |legacy_model|
    context "when a completed #{legacy_model} draft exists" do
      let!(:legacy_draft) do
        create(:ai_work_metadata, work_id: work.id, model: legacy_model,
                                  status: :finished, metadata_json: { text_field.id.to_s => 'Original title' })
      end

      it 'creates a Gemini draft and preserves the historical draft' do
        expect { result }.to change { work.ai_work_metadata.count }.by(1)
        expect(result.success?).to be_truthy
        expect(work.ai_work_metadata.order(:id).last.model).to eq(AiWorkMetadata::DEFAULT_MODEL)
        expect(legacy_draft.reload.model).to eq(legacy_model)
        expect(legacy_draft.metadata_json).to eq({ text_field.id.to_s => 'Original title' })
        expect(legacy_draft).to be_status_finished
      end
    end
  end

  context 'when the collection has no metadata fields' do
    let!(:collection) { create(:collection, owner_user_id: owner.id) }
    let!(:work) { create(:work, collection: collection) }
    let!(:text_field) { nil }

    it 'fails with an argument error' do
      expect(result.success?).to be_falsey
      expect(result.full_errors.message).to eq('Collection has no metadata fields configured')
    end
  end

  %i[new processing].each do |status|
    context "when a draft is #{status}" do
      before { create(:ai_work_metadata, work: work, status: status) }

      it 'blocks the user from creating a duplicate' do
        expect { result }.not_to change { work.ai_work_metadata.count }
        expect(result.full_errors).to be_a(described_class::AlreadyRunning)
      end
    end
  end

  it 'rolls back the attempt when the job cannot be queued' do
    allow(AiWorkMetadata::GenerateJob).to receive(:perform_later).and_return(false)

    expect { result }.not_to change { work.ai_work_metadata.count }
    expect(result.full_errors).to be_a(ActiveJob::EnqueueError)
  end

  context 'when user has no permission' do
    let!(:user) { create(:unique_user) }
    let!(:collection) { create(:collection, owner_user_id: owner.id, visibility: :private, blocked_users: [user]) }

    it 'blocks the user' do
      expect(result.success?).to be_falsey
      expect(result.full_errors.message).to eq('User has no permission to create AiWorkMetadata on this work')
    end
  end
end
