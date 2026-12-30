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

  it 'does not queue the analysis when the owner cancelled meanwhile' do
    create(:ai_transcription, page_id: page.id, status: :finished)
    allow(Segmentation::Lib::WorkTranscription).to receive(:complete?).and_wrap_original do |m, *args|
      SegmentationRun.find(run.id).discard!
      m.call(*args)
    end

    expect { perform }.not_to have_enqueued_job(Segmentation::AnalyzeJob)
    expect(run.reload).to be_discarded
  end

  it 'stops checking once the owner cancelled' do
    allow(Segmentation::Lib::WorkTranscription).to receive(:launch!) { SegmentationRun.find(run.id).discard! }

    expect { perform }.not_to have_enqueued_job(described_class)
  end

  it 'fails the run and emails the owner when transcription cannot start' do
    allow(Segmentation::Lib::WorkTranscription).to receive(:launch!).and_raise(StandardError, 'no credits')

    expect { expect { perform }.to raise_error(StandardError, 'no credits') }
      .to have_enqueued_mail(UserMailer, :segmentation_run_finished).with(run, 'failed')
    expect(run.reload).to have_attributes(status: 'failed', error_message: 'no credits')
  end

  it 'keeps a cancelled run cancelled when transcription fails' do
    allow(Segmentation::Lib::WorkTranscription).to receive(:launch!) do
      SegmentationRun.find(run.id).discard!
      raise StandardError, 'no credits'
    end

    expect { expect { perform }.to raise_error(StandardError) }.not_to have_enqueued_mail
    expect(run.reload).to be_discarded
  end

  it 'fails the run and emails the owner when the analysis cannot be queued' do
    create(:ai_transcription, page_id: page.id, status: :finished)
    allow(Segmentation::AnalyzeJob).to receive(:perform_later).and_return(false)

    expect { expect { perform }.to raise_error(RuntimeError, 'Could not queue the analysis') }
      .to have_enqueued_mail(UserMailer, :segmentation_run_finished).with(run, 'failed')
    expect(run.reload).to have_attributes(status: 'failed', error_message: 'Could not queue the analysis')
  end

  it 'fails the run when the next transcription check cannot be queued' do
    create(:ai_transcription, page_id: page.id, status: :processing)
    configured = instance_double(ActiveJob::ConfiguredJob, perform_later: false)
    allow(described_class).to receive(:set).with(wait: described_class::WAIT).and_return(configured)

    expect { perform }.to raise_error(RuntimeError, 'Could not queue the next transcription check')
    expect(run.reload).to have_attributes(status: 'failed', error_message: 'Could not queue the next transcription check')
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
