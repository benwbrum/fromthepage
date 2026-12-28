require 'spec_helper'

describe Segmentation::StartCreatingWorks do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:pages) { (1..3).map { |position| create(:page, work: work, position: position) } }
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :ready, error_message: 'Earlier failure') }
  let!(:first) { run.segmentation_items.create!(page: pages[0], ai_title: 'First', title: 'First') }
  let!(:second) { run.segmentation_items.create!(page: pages[1], title: 'Second', title_source: :manual) }

  def start(user: owner)
    described_class.new(run: run, user: user).call
  end

  it 'hands the run to the job' do
    expect { expect(start).to be_success }.to have_enqueued_job(Segmentation::CreateWorksJob).with(user_id: owner.id, run_id: run.id)
    expect(run.reload).to have_attributes(status: 'creating', error_message: nil)
  end

  it 'names the works whose titles are missing or too short' do
    second.update!(title: nil)
    run.segmentation_items.create!(page: pages[2], title: 'AB')

    expect(start.full_errors.message).to eq('Every work needs a title of at least 3 characters. Works to fix: 2, 3')
    expect(run.reload).to be_ready
  end

  it 'refuses other users and runs that are not ready' do
    expect(start(user: create(:unique_user)).full_errors.message).to eq('Only the owner can review this split')

    run.update!(status: :created)
    expect(start.full_errors.message).to eq('These suggestions are no longer open for review')
  end

  it 'reopens the run for review if the job cannot be queued' do
    allow(Segmentation::CreateWorksJob).to receive(:perform_later).and_return(false)

    expect(start.full_errors.message).to eq('Could not queue the works for creating')
    expect(run.reload).to have_attributes(status: 'ready', error_message: 'Could not queue the works for creating')
  end
end
