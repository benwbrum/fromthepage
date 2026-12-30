require 'spec_helper'

describe Segmentation::Lib::WorkTranscription do
  include ActiveJob::TestHelper

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:done) { create(:page, work: work, position: 1) }
  let!(:untouched) { create(:page, work: work, position: 2) }
  let!(:other_work_page) { create(:page, work: create(:work, collection: collection, pages: []), position: 1) }

  before do
    Current.user = owner
    create(:ai_transcription, page_id: done.id, status: :finished)
  end

  it 'lists the work’s pages that were never sent for transcription' do
    expect(described_class.untranscribed_pages(work)).to contain_exactly(untouched)
    expect(described_class.complete?(work)).to be(false)
  end

  it 'launches transcription for those pages only' do
    expect { expect(described_class.launch!(work, owner)).to be(true) }
      .to have_enqueued_job(AiTranscription::BulkGenerateJob).with(collection_id: collection.id, user_id: owner.id, scope: { work_ids: [work.id] })

    expect(untouched.reload.ai_transcription).to be_status_processing
    expect(other_work_page.reload.ai_transcription).to be_nil
    expect(described_class.in_progress?(work)).to be(true)
  end

  it 'puts the transcriptions back to new when the job cannot be queued, so a later launch sends them' do
    allow(AiTranscription::BulkGenerateJob).to receive(:perform_later).and_return(false)

    expect { described_class.launch!(work, owner) }.to raise_error(RuntimeError, 'Could not queue the transcription')
    expect(untouched.reload.ai_transcription).to be_status_new
    expect(done.reload.ai_transcription).to be_status_finished
    expect(described_class.in_progress?(work)).to be(false)
    expect(described_class.untranscribed_pages(work)).to contain_exactly(untouched)
  end

  it 'puts the transcriptions back to new when queueing raises' do
    allow(AiTranscription::BulkGenerateJob).to receive(:perform_later).and_raise(ActiveRecord::ConnectionNotEstablished, 'queue down')

    expect { described_class.launch!(work, owner) }.to raise_error(ActiveRecord::ConnectionNotEstablished)
    expect(untouched.reload.ai_transcription).to be_status_new
  end

  it 'launches a transcription left new instead of waiting on it' do
    create(:ai_transcription, page_id: untouched.id, status: :new)

    expect(described_class.in_progress?(work)).to be(false)
    expect(described_class.launch!(work, owner)).to be(true)
    expect(untouched.reload.ai_transcription).to be_status_processing
  end

  it 'is complete once every page is transcribed or has failed' do
    create(:ai_transcription, page_id: untouched.id, status: :error)

    expect(described_class.complete?(work)).to be(true)
    expect(described_class.launch!(work, owner)).to be(false)
  end
end
