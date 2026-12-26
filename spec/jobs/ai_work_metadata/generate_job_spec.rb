require 'spec_helper'

describe AiWorkMetadata::GenerateJob do
  include ActiveJob::TestHelper

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection) }
  let!(:text_field) do
    create(:transcription_field, :as_metadata, :text_field,
           label: 'Title', collection: collection, position: 1, line_number: 1)
  end

  let!(:ai_work_metadata) do
    create(:ai_work_metadata, work_id: work.id, model: AiWorkMetadata::DEFAULT_MODEL, prompt: 'Sample prompt',
                              status: :processing, metadata_json: nil, reasoning: nil)
  end

  subject(:worker) { described_class.new }

  # #6116: AiWorkMetadata::Create enqueues this inside a transaction
  describe 'enqueueing inside a transaction' do
    it 'is stored in the same transaction on Solid Queue' do
      allow(described_class).to receive(:queue_adapter_name).and_return('solid_queue')

      expect(described_class.enqueue_after_transaction_commit).to eq(:never)
    end

    # The in-process :async adapter, the F/OSS default, runs the job on another connection
    it 'waits for the commit on other adapters' do
      expect(described_class.queue_adapter_name).not_to eq('solid_queue')

      ActiveRecord::Base.transaction do
        described_class.perform_later(user_id: owner.id, ai_work_metadata_id: ai_work_metadata.id)

        expect(enqueued_jobs).to be_empty
      end
      expect(enqueued_jobs.map { |job| job['job_class'] }).to eq([described_class.name])
    end
  end

  let(:perform_worker) do
    worker.perform(user_id: owner.id, ai_work_metadata_id: ai_work_metadata.id)
  end

  context 'success' do
    let(:response_json) { { text_field.id.to_s => 'A great title' }.to_json }
    let(:success_result) do
      instance_double('Result', success?: true, ai_work_metadata: ai_work_metadata)
    end

    before do
      allow(AiWorkMetadata::Generate).to receive(:new).with(ai_work_metadata: ai_work_metadata).and_return(
        instance_double(AiWorkMetadata::Generate, call: success_result)
      )
    end

    it 'marks the record as finished' do
      perform_enqueued_jobs do
        perform_worker
      end

      expect(ai_work_metadata.reload.status).to eq('finished')
    end

    it 'claims a work-level draft once, even if the job is delivered again' do
      ai_work_metadata.update!(status: :new, generation_configuration: AiWorkMetadata::Lib::Configuration.capture(collection))
      expect(AiWorkMetadata::Generate).to receive(:new).with(ai_work_metadata: ai_work_metadata).once.and_call_original
      allow_any_instance_of(AiWorkMetadata::Lib::Gemini::GenerateHandler).to receive(:perform)
        .and_return([response_json, nil, {}, nil])

      2.times { worker.perform(user_id: owner.id, ai_work_metadata_id: ai_work_metadata.id) }

      expect(ai_work_metadata.reload).to be_status_finished
    end

    context 'when user is admin' do
      let!(:admin) { create(:unique_user, :admin) }
      let(:perform_worker) do
        worker.perform(user_id: admin.id, ai_work_metadata_id: ai_work_metadata.id)
      end

      it 'marks the record as finished' do
        perform_enqueued_jobs do
          perform_worker
        end

        expect(ai_work_metadata.reload.status).to eq('finished')
      end
    end
  end

  context 'failure' do
    let(:error) { StandardError.new('some generation error') }
    let(:failure_result) do
      instance_double('Result', success?: false, ai_work_metadata: ai_work_metadata, full_errors: error)
    end

    before do
      allow(AiWorkMetadata::Generate).to receive(:new).with(ai_work_metadata: ai_work_metadata).and_return(
        instance_double(AiWorkMetadata::Generate, call: failure_result)
      )
    end

    it 'stores the error message and status' do
      expect {
        perform_enqueued_jobs do
          perform_worker
        end
      }.to raise_error

      ai_work_metadata.reload
      expect(ai_work_metadata.status).to eq('error')
      expect(ai_work_metadata.error_message).to eq('some generation error')
    end
  end

  %w[claude-sonnet-4-6 gpt-4o].each do |model|
    context "when a legacy pending record uses #{model}" do
      before { ai_work_metadata.update!(model: model) }

      it 'stores an unsupported-model error without calling Gemini' do
        expect(AiWorkMetadata::Lib::Gemini::GenerateHandler).not_to receive(:new)

        expect { perform_worker }.to raise_error(ArgumentError, /only supports Gemini models/)
        expect(ai_work_metadata.reload).to be_status_error
        expect(ai_work_metadata.model).to eq(model)
        expect(ai_work_metadata.error_message).to eq('AI Draft Metadata generation only supports Gemini models')
      end
    end
  end

  describe "deleting a run's subject heading caches" do
    let!(:run) do
      AiWorkMetadataRun.create!(collection: collection, kind: 'all', started_at: Time.current,
                                subject_heading_caches: { '1' => { 'name' => 'cachedContents/run', 'model' => 'gemini-3.6-flash' } })
    end
    let(:success) { true }

    before do
      ai_work_metadata.update!(ai_work_metadata_run: run)
      allow_any_instance_of(AiWorkMetadata::Lib::PromptBuilder).to receive(:build).and_return('Prompt')
      allow(AiWorkMetadata::Generate).to receive(:new) do
        instance_double(AiWorkMetadata::Generate, call: instance_double(AiWorkMetadata::Generate,
                                                                          success?: success, ai_work_metadata: ai_work_metadata,
                                                                          full_errors: StandardError.new('Gemini failed')))
      end
      allow(AiWorkMetadata::Lib::SubjectHeadingCache).to receive(:delete_all)
    end

    it "deletes them after the run's last draft" do
      worker.perform(user_id: owner.id, ai_work_metadata_id: ai_work_metadata.id)

      expect(AiWorkMetadata::Lib::SubjectHeadingCache).to have_received(:delete_all).with(run)
    end

    it 'keeps them while other drafts in the run are waiting' do
      create(:ai_work_metadata, work_id: create(:work, collection: collection).id, ai_work_metadata_run: run, status: :new)

      worker.perform(user_id: owner.id, ai_work_metadata_id: ai_work_metadata.id)

      expect(AiWorkMetadata::Lib::SubjectHeadingCache).not_to have_received(:delete_all)
    end

    context 'when the last draft fails' do
      let(:success) { false }

      it 'still deletes them' do
        expect { worker.perform(user_id: owner.id, ai_work_metadata_id: ai_work_metadata.id) }.to raise_error(StandardError, 'Gemini failed')

        expect(ai_work_metadata.reload).to be_status_error
        expect(AiWorkMetadata::Lib::SubjectHeadingCache).to have_received(:delete_all).with(run)
      end
    end

    it "still deletes them when the run's last draft fails the permission check" do
      outsider = create(:unique_user)

      expect { worker.perform(user_id: outsider.id, ai_work_metadata_id: ai_work_metadata.id) }
        .to raise_error(ArgumentError, /no permission/)
      expect(ai_work_metadata.reload).to be_status_error
      expect(AiWorkMetadata::Generate).not_to have_received(:new)
      expect(AiWorkMetadata::Lib::SubjectHeadingCache).to have_received(:delete_all).with(run)
    end

    it 'does not fail the draft when cleanup fails' do
      allow(AiWorkMetadata::Lib::SubjectHeadingCache).to receive(:delete_all).and_raise(StandardError, 'network')

      expect { worker.perform(user_id: owner.id, ai_work_metadata_id: ai_work_metadata.id) }.not_to raise_error
      expect(ai_work_metadata.reload).to be_status_finished
    end
  end

  context 'no permission' do
    let!(:user) { create(:unique_user) }

    let(:perform_worker) do
      worker.perform(user_id: user.id, ai_work_metadata_id: ai_work_metadata.id)
    end

    it 'raises and stores an error' do
      expect {
        perform_enqueued_jobs do
          perform_worker
        end
      }.to raise_error

      ai_work_metadata.reload
      expect(ai_work_metadata.status).to eq('error')
      expect(ai_work_metadata.error_message).to eq('User has no permission to create AiWorkMetadata on this work')
    end
  end
end
