require 'spec_helper'

describe AiWorkMetadata::StartRun do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:field) { create(:transcription_field, :as_metadata, :text_field, label: 'Title', collection: collection) }
  let(:long) { ' Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor.' * 3 }
  let!(:works) do
    Array.new(3) { |i| create(:work, collection: collection, title: "Work #{i}", pages: []) }
  end
  let!(:pages) { works.map { |work| create(:page, work: work, status: :new) } }

  before do
    Current.user = owner
    ActiveJob::Base.queue_adapter = :test
  end

  def start(kind = :sample)
    AiWorkMetadata::StartRun.new(collection: collection, user: owner, kind: kind).call
  end

  def transcribe_all(status: :finished)
    AiTranscription.where(page_id: pages.map(&:id)).delete_all
    pages.each_with_index { |page, i| create(:ai_transcription, page_id: page.id, status: status, source_text: "Text #{i}.#{long}") }
  end

  context 'when pages have no AI transcription' do
    it 'transcribes the collection first and waits before choosing the sample or drafting' do
      result = nil
      expect { result = start }.to have_enqueued_job(AiTranscription::BulkGenerateJob)
        .and have_enqueued_job(AiWorkMetadata::StartRunJob)
      expect(result).to be_success
      expect(result.run).to be_waiting
      expect(AiTranscription.where(page_id: pages.map(&:id)).count).to eq(3)
      expect(described_class.sample_set(collection)).to be_nil
      expect(AiWorkMetadata.where(work_id: works.map(&:id))).to be_empty
    end

    it 'does not start a second run while one is waiting' do
      start
      expect(start).not_to be_success
      expect(collection.ai_work_metadata_runs.count).to eq(1)
    end
  end

  describe AiWorkMetadata::StartRunJob do
    let!(:run) { start.run }

    it 'keeps waiting while transcription is in progress' do
      expect { described_class.perform_now(user_id: owner.id, run_id: run.id) }.to have_enqueued_job(described_class).with(user_id: owner.id, run_id: run.id)
      expect(run.reload).to be_waiting
    end

    it 'chooses the sample from the transcribed works and queues drafts once every page is transcribed' do
      transcribe_all
      expect { described_class.perform_now(user_id: owner.id, run_id: run.id) }.to have_enqueued_job(AiWorkMetadata::BulkGenerateJob)
      expect(run.reload).not_to be_waiting
      expect(AiWorkMetadata::StartRun.sample_set(collection).works).to match_array(works)
      expect(run.ai_work_metadata.pluck(:work_id)).to match_array(works.map(&:id))
    end

    it 'does not hold drafting up for pages whose transcription failed' do
      transcribe_all
      AiTranscription.find_by(page_id: pages.first.id).update!(status: :error)
      described_class.perform_now(user_id: owner.id, run_id: run.id)
      expect(run.reload).not_to be_waiting
    end

    it 'transcribes pages added while waiting' do
      transcribe_all
      new_page = create(:page, work: works.first, status: :new)
      expect { described_class.perform_now(user_id: owner.id, run_id: run.id) }.to have_enqueued_job(AiTranscription::BulkGenerateJob)
      expect(AiTranscription.where(page_id: new_page.id)).to exist
      expect(run.reload).to be_waiting
    end
  end

  it 'starts drafting straight away when the collection is already transcribed' do
    transcribe_all
    result = nil
    expect { result = start(:all) }.not_to have_enqueued_job(AiTranscription::BulkGenerateJob)
    expect(result.run).not_to be_waiting
    expect(result.run.ai_work_metadata.pluck(:status).uniq).to eq(['new'])
  end

  context 'when the drafts cannot be created' do
    before do
      transcribe_all
      allow(AiWorkMetadata::BulkCreate).to receive(:new).and_wrap_original do |original, **args|
        original.call(**args).tap { |bulk| allow(bulk).to receive(:perform).and_raise('Database error') }
      end
    end

    it 'reports the error and deletes the run so a new one can start' do
      result = start(:all)

      expect(result).not_to be_success
      expect(result.full_errors.message).to eq('Database error')
      expect(AiWorkMetadataRun.where(collection_id: collection.id)).to be_empty
      expect(AiWorkMetadata.where(work_id: works.map(&:id))).to be_empty
    end

    it 'deletes a run that was waiting for transcription' do
      run = collection.ai_work_metadata_runs.create!(kind: 'all', user: owner)

      expect { described_class.begin!(run) }.to raise_error('Database error')
      expect(AiWorkMetadataRun.exists?(run.id)).to be(false)
    end

    it 'keeps a run that another caller started after this one failed' do
      run = collection.ai_work_metadata_runs.create!(kind: 'all', user: owner)
      allow(run).to receive(:with_lock).and_wrap_original do |original, &block|
        original.call(&block)
      ensure
        AiWorkMetadataRun.where(id: run.id).update_all(started_at: Time.current)
      end

      expect { described_class.begin!(run) }.to raise_error('Database error')
      expect(AiWorkMetadataRun.find(run.id).started_at).to be_present
    end
  end

  context 'for the works a split created (#6161)' do
    let!(:segmentation_run) do
      create(:segmentation_run, work: works[0], user: owner, status: :created, works_created_at: Time.current).tap do |run|
        works.first(2).each_with_index { |work, i| run.segmentation_items.create!(page: pages[i], title: work.title, work: work) }
      end
    end

    def start_split(run = segmentation_run)
      AiWorkMetadata::StartRun.new(collection: collection, user: owner, kind: :split, segmentation_run: run).call
    end

    it 'drafts the split\'s works at once, with each reviewed title in the prompt' do
      result = nil
      expect { result = start_split }.to have_enqueued_job(AiWorkMetadata::BulkGenerateJob)
      expect(AiTranscription::BulkGenerateJob).not_to have_been_enqueued
      expect(result).to be_success
      expect(result.run).not_to be_waiting
      expect(result.run.segmentation_run).to eq(segmentation_run)
      expect(segmentation_run.metadata_run).to eq(result.run)
      drafts = result.run.ai_work_metadata.order(:work_id)
      expect(drafts.map(&:work_id)).to eq(works.first(2).map(&:id))
      expect(drafts.first.prompt).to include('titled this document "Work 0"')
    end

    it 'leaves the split\'s works out of a later remainder run' do
      start_split
      expect(described_class.remaining_work_ids(collection)).to eq([works[2].id])
    end

    it 'drafts a split\'s works only once' do
      start_split
      result = start_split
      expect(result).not_to be_success
      expect(result.full_errors.message).to include('already been drafted')
    end

    it 'checks and starts under the split\'s lock, so a second request finds the first one\'s run' do
      expect(segmentation_run).to receive(:with_lock).and_wrap_original do |original, &block|
        collection.ai_work_metadata_runs.create!(kind: 'split', user: owner, segmentation_run: segmentation_run)
        original.call(&block)
      end
      result = start_split
      expect(result.full_errors.message).to include('already been drafted')
      expect(segmentation_run.ai_work_metadata_runs.count).to eq(1)
    end

    it 'waits for drafts already under way for the split\'s works' do
      create(:ai_work_metadata, work: works[1], status: :processing)
      result = start_split
      expect(result.full_errors.message).to include('already being drafted')
      expect(segmentation_run.ai_work_metadata_runs).to be_empty
    end

    it 'rolls back the run when its drafts cannot be queued' do
      allow(AiWorkMetadata::BulkCreate).to receive(:new).and_raise('Database error')
      expect(start_split).not_to be_success
      expect(segmentation_run.ai_work_metadata_runs).to be_empty
    end

    it 'refuses a split whose works are not created yet' do
      segmentation_run.update!(status: :ready)
      expect(start_split.full_errors.message).to include('not created by a split')
      expect(start_split(nil)).not_to be_success
    end

    it 'refuses a split from another collection' do
      segmentation_run.update!(work: create(:work))
      expect(start_split.full_errors.message).to include('not in this collection')
    end
  end
end
