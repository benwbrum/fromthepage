require 'spec_helper'

describe AiWorkMetadata::BulkCreate do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work_1) { create(:work, collection: collection) }
  let!(:work_2) { create(:work, collection: collection) }
  let!(:text_field) do
    create(:transcription_field, :as_metadata, :text_field,
           label: 'Title', collection: collection, position: 1, line_number: 1)
  end

  let(:user) { owner }
  let(:scope) { nil }
  let(:model) { nil }

  let(:result) do
    described_class.new(collection: collection, user: user, scope: scope, model: model).call
  end

  before do
    Current.user = user
  end

  it 'initializes processing ai_work_metadata records for every work' do
    expect(result.success?).to be_truthy
    records = collection.works.includes(:ai_work_metadata).flat_map(&:ai_work_metadata)
    expect(records.size).to eq(2)
    expect(records.map(&:status).uniq).to eq(['processing'])
    expect(records.map(&:prompt)).to all(include(text_field.id.to_s))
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
        create(:ai_work_metadata, work_id: work_1.id, model: legacy_model,
                                  status: :finished, metadata_json: { text_field.id.to_s => 'Original title' })
      end

      it 'creates a Gemini draft and preserves the historical draft' do
        expect { result }.to change { work_1.ai_work_metadata.count }.by(1)
        expect(result.success?).to be_truthy
        expect(work_1.ai_work_metadata.order(:id).last.model).to eq(AiWorkMetadata::DEFAULT_MODEL)
        expect(legacy_draft.reload.model).to eq(legacy_model)
        expect(legacy_draft.metadata_json).to eq({ text_field.id.to_s => 'Original title' })
        expect(legacy_draft).to be_status_finished
      end
    end
  end

  context 'when the collection has no metadata fields' do
    let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
    let!(:work_1) { create(:work, collection: collection) }
    let!(:work_2) { create(:work, collection: collection) }
    let!(:text_field) { nil }

    it 'fails with an argument error' do
      expect(result.success?).to be_falsey
      expect(result.full_errors.message).to eq('Collection has no metadata fields configured')
    end
  end

  context 'when scoped to a single work' do
    let(:scope) { { work_ids: [work_1.id] } }

    it 'only initializes records for the scoped work' do
      expect(result.success?).to be_truthy
      records = collection.works.includes(:ai_work_metadata).flat_map(&:ai_work_metadata)
      expect(records.size).to eq(1)
      expect(records.first.work_id).to eq(work_1.id)
    end
  end

  context 'when an ai_work_metadata already exists for a work' do
    context 'when status is new' do
      let!(:ai_work_metadata) { create(:ai_work_metadata, work_id: work_1.id, status: :new) }

      it 'updates the existing record instead of creating a new one' do
        expect(result.success?).to be_truthy
        records = collection.works.includes(:ai_work_metadata).flat_map(&:ai_work_metadata)
        expect(records.size).to eq(2)
        expect(records.map(&:id)).to include(ai_work_metadata.id)
        expect(ai_work_metadata.reload.status).to eq('processing')
      end
    end

    context 'when status is finished with values' do
      let!(:ai_work_metadata) do
        create(:ai_work_metadata, work_id: work_1.id, status: :finished,
                                  metadata_json: { text_field.id.to_s => 'A title' })
      end

      it 'leaves the finished record untouched' do
        expect(result.success?).to be_truthy
        expect(ai_work_metadata.reload).to be_status_finished
        expect(ai_work_metadata.metadata_json).to eq({ text_field.id.to_s => 'A title' })
      end
    end

    context 'when status is finished but every field came back null' do
      let!(:ai_work_metadata) do
        create(:ai_work_metadata, work_id: work_1.id, status: :finished, prompt: 'Old prompt',
                                  metadata_json: { text_field.id.to_s => nil })
      end

      it 'requeues the existing record with a rebuilt prompt' do
        expect(result.success?).to be_truthy
        expect(work_1.ai_work_metadata.count).to eq(1)
        expect(ai_work_metadata.reload).to be_status_processing
        expect(ai_work_metadata.prompt).to include(text_field.id.to_s)
      end
    end

    context 'when status is processing' do
      let!(:ai_work_metadata) { create(:ai_work_metadata, work_id: work_1.id, status: :processing) }

      it 'leaves the in-progress record untouched and does not create a duplicate' do
        expect(result.success?).to be_truthy
        records = collection.works.includes(:ai_work_metadata).flat_map(&:ai_work_metadata)
        expect(records.size).to eq(2)
      end
    end
  end

  context 'when a collection run overlaps work-level drafting' do
    let!(:run) { collection.ai_work_metadata_runs.create!(kind: 'all', user: owner) }
    let!(:finished) { create(:ai_work_metadata, work: work_1, status: :finished) }
    let!(:queued) do
      create(:ai_work_metadata, work: work_2, status: :new,
             generation_configuration: AiWorkMetadata::Lib::Configuration.capture(collection))
    end

    it 'preserves completed drafts and leaves queued work-level attempts alone' do
      result = described_class.new(collection: collection, user: owner, run: run).call

      expect(result.success?).to be(true)
      expect(run.ai_work_metadata.pluck(:work_id)).to eq([work_1.id])
      expect(finished.reload).to be_status_finished
      expect(finished.ai_work_metadata_run_id).to be_nil
      expect(queued.reload).to be_status_new
      expect(queued.ai_work_metadata_run_id).to be_nil
    end
  end

  context 'when user has no permission' do
    let!(:user) { create(:unique_user) }
    let!(:collection) { create(:collection, owner_user_id: owner.id, visibility: :private, blocked_users: [user], works: []) }

    it 'blocks the user' do
      expect(result.success?).to be_falsey
      expect(result.full_errors.message).to eq('User has no permission to create AiWorkMetadata on this work')
    end
  end

  context "when one work's text is too long for a prompt" do
    before do
      stub_const('AiWorkMetadata::MAX_PROMPT_BYTES', 50_000)
      allow_any_instance_of(Work).to receive(:plaintext_for_ai) { |work| work.id == work_1.id ? 'x' * 60_000 : 'Short text' }
    end

    it 'fails that work alone and drafts the others' do
      expect(result).to be_success
      long_draft = work_1.ai_work_metadata.sole
      expect(long_draft).to be_status_error
      expect(long_draft.prompt).to be_nil
      expect(long_draft.metadata['error_message']).to include('too long for an AI metadata draft')
      expect(work_2.ai_work_metadata.sole).to be_status_processing
    end

    it 'fails an existing draft that would be requeued' do
      draft = create(:ai_work_metadata, work_id: work_1.id, status: :finished, prompt: 'Old prompt',
                                        metadata_json: { text_field.id.to_s => nil })

      expect(result).to be_success
      expect(draft.reload).to be_status_error
      expect(draft.metadata['error_message']).to include('too long for an AI metadata draft')
    end
  end

  it 'stores prompts longer than 64 KB' do
    allow_any_instance_of(Work).to receive(:plaintext_for_ai).and_return('x' * 100_000)

    expect(result).to be_success
    expect(work_1.ai_work_metadata.sole.prompt.bytesize).to be > 100_000
  end
end
