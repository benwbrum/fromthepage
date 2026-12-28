require 'spec_helper'

describe Segmentation::StartRun do
  include ActiveJob::TestHelper

  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }

  before do
    create(:page, work: work, position: 1)
    create(:page, work: work, position: 2)
  end

  def start(user: owner, instructions: 'Title pattern: <date>')
    described_class.new(work: work, user: user, title_instructions: instructions).call
  end

  it 'records a waiting run with the model, thinking level and instructions, and queues it' do
    result = nil
    expect { result = start }.to have_enqueued_job(Segmentation::StartRunJob)

    expect(result).to be_success
    expect(result.run).to have_attributes(work: work, user: owner, status: 'waiting', model: SegmentationRun::MODEL,
                                          thinking_level: 'medium', title_instructions: 'Title pattern: <date>')
  end

  it 'uses the default instructions when none are given' do
    expect(start(instructions: " \n").run.title_instructions).to eq(Segmentation::Lib::PromptBuilder::DEFAULT_INSTRUCTIONS)
  end

  it 'saves the instructions on the collection for the next split' do
    start

    expect(collection.reload.segmentation_title_instructions).to eq('Title pattern: <date>')
  end

  it 'refuses a second run while one is active' do
    start

    result = start
    expect(result).not_to be_success
    expect(result.full_errors.message).to eq('This work is already being split')
  end

  it 'refuses a new run while suggestions wait for review' do
    start.run.update!(status: :ready)

    expect(start.full_errors.message).to eq('This work is already being split')
  end

  it 'allows a new run once the last one failed or was discarded' do
    start.run.update!(status: :failed)
    expect(start).to be_success

    SegmentationRun.where(work_id: work.id).last.discard!
    expect(start).to be_success
  end

  it 'fails the run, freeing the work, when it cannot be queued' do
    allow(Segmentation::StartRunJob).to receive(:perform_later).and_return(false)

    result = start
    expect(result).not_to be_success
    expect(result.full_errors.message).to eq('Could not queue this work for splitting')
    expect(SegmentationRun.where(work_id: work.id).sole).to be_failed
  end

  it 'fails the run when queueing raises' do
    allow(Segmentation::StartRunJob).to receive(:perform_later).and_raise(ActiveRecord::ConnectionNotEstablished, 'queue down')

    expect(start.full_errors.message).to eq('queue down')
    expect(SegmentationRun.where(work_id: work.id).sole).to have_attributes(status: 'failed', error_message: 'queue down')
  end

  it 'refuses users who do not own the work' do
    result = start(user: create(:unique_user))

    expect(result).not_to be_success
    expect(result.full_errors.message).to eq('Only the owner can split this work')
  end

  it 'refuses collections whose owner does not have segmentation enabled' do
    owner.update!(segmentation_enabled: false)

    expect(start.full_errors.message).to eq('Splitting works is not enabled for this collection')
  end

  it 'refuses works with fewer than two pages' do
    Page.where(work_id: work.id).order(:position).last.destroy

    expect(start.full_errors.message).to eq('This work has too few pages to split')
  end
end
