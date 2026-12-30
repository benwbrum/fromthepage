require 'spec_helper'

describe Segmentation::AnalyzeJob do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:work) { create(:work, collection: create(:collection, owner_user_id: owner.id, works: []), owner_user_id: owner.id, pages: []) }
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :analyzing) }
  let(:analyze) { instance_double(Segmentation::Analyze) }

  before { allow(Segmentation::Analyze).to receive(:new).with(run: run).and_return(analyze) }

  def perform
    described_class.new.perform(user_id: owner.id, run_id: run.id)
  end

  it 'analyzes the run and emails the owner when the suggestions are ready' do
    allow(analyze).to receive(:call) do
      run.update!(status: :ready)
      instance_double(Segmentation::Analyze, success?: true)
    end

    expect { perform }.to have_enqueued_mail(UserMailer, :segmentation_run_finished).with(run, 'ready')
    expect(analyze).to have_received(:call)
  end

  it 'sends nothing when the run was discarded while Gemini was working' do
    allow(analyze).to receive(:call) do
      run.update!(status: :discarded)
      instance_double(Segmentation::Analyze, success?: true)
    end

    expect { perform }.not_to have_enqueued_mail(UserMailer, :segmentation_run_finished)
  end

  it 'records the failure on the run, without the API key, emails the owner and re-raises' do
    error = StandardError.new('HTTP 500 for https://generativelanguage.googleapis.com/v1beta/models/x?key=secret')
    allow(analyze).to receive(:call).and_return(instance_double(Segmentation::Analyze, success?: false, full_errors: error))

    expect { expect { perform }.to raise_error(error) }.to have_enqueued_mail(UserMailer, :segmentation_run_finished)
    expect(run.reload).to be_failed
    expect(run.error_message).to include('key=[FILTERED]')
    expect(run.error_message).not_to include('secret')
  end

  it 'leaves a run discarded while Gemini was failing discarded, without an email' do
    allow(analyze).to receive(:call) do
      run.update!(status: :discarded)
      instance_double(Segmentation::Analyze, success?: false, full_errors: StandardError.new('boom'))
    end

    expect { perform }.not_to have_enqueued_mail(UserMailer, :segmentation_run_finished)
    expect(run.reload).to be_discarded
  end

  it 'skips runs that are not being analyzed' do
    run.update!(status: :ready)

    perform
    expect(Segmentation::Analyze).not_to have_received(:new)
  end
end
