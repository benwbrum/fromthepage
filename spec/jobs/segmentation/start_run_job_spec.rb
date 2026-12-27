require 'spec_helper'

describe Segmentation::StartRunJob do
  include ActiveJob::TestHelper

  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:page) { create(:page, work: work, position: 1) }
  let!(:run) { create(:segmentation_run, work: work, user: owner) }

  def perform
    described_class.perform_now(user_id: owner.id, run_id: run.id)
  end

  it 'launches transcription for untranscribed pages and checks again later' do
    expect { perform }.to have_enqueued_job(AiTranscription::BulkGenerateJob)
      .and have_enqueued_job(described_class).with(user_id: owner.id, run_id: run.id)

    expect(run.reload).to be_waiting
  end

  it 'queues the analysis once every page is transcribed' do
    create(:ai_transcription, page_id: page.id, status: :finished)

    expect { perform }.to have_enqueued_job(Segmentation::AnalyzeJob).with(user_id: owner.id, run_id: run.id)
    expect(run.reload).to be_analyzing
  end

  it 'leaves runs that are no longer waiting alone' do
    run.update!(status: :failed)

    expect { perform }.not_to have_enqueued_job
  end

  it 'fails the run when its work is gone' do
    run.update_columns(work_id: nil)

    perform
    expect(run.reload).to have_attributes(status: 'failed', error_message: 'The work for this run no longer exists')
  end
end
