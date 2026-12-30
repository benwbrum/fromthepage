require 'spec_helper'

describe Segmentation::CreateWorksJob do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:pages) { (1..2).map { |position| create(:page, work: work, position: position) } }
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :creating) }

  before do
    run.segmentation_items.create!(page: pages[0], title: 'First letter')
    run.segmentation_items.create!(page: pages[1], title: 'Second letter')
  end

  def perform
    described_class.perform_now(user_id: owner.id, run_id: run.id)
  end

  it 'creates the works' do
    perform

    expect(run.reload).to be_created
    expect(run.created_works.map(&:title)).to eq(['First letter', 'Second letter'])
  end

  it 'reopens the run for review when creating fails' do
    run.items.last.update_columns(title: 'X')

    expect { perform }.to raise_error(ActiveRecord::RecordInvalid)
    expect(run.reload).to be_ready
    expect(run.error_message).to include('Title')
    expect(work.pages.count).to eq(2)
  end

  it 'does nothing for runs that are not creating' do
    run.update!(status: :ready)
    expect(Segmentation::CreateWorks).not_to receive(:new)

    perform
  end
end
