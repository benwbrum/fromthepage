require 'spec_helper'

describe SegmentationRun do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:work) { create(:work, collection: create(:collection, owner_user_id: owner.id, works: []), owner_user_id: owner.id, pages: []) }
  let!(:pages) { [2, 1].map { |position| create(:page, work: work, position: position) } }
  let!(:run) { create(:segmentation_run, work: work, user: owner) }

  it 'lists its items in page order' do
    later = run.segmentation_items.create!(page: pages[0], title: 'Second')
    earlier = run.segmentation_items.create!(page: pages[1], title: 'First')

    expect(run.items).to eq([earlier, later])
  end

  it 'counts waiting and analyzing runs as active' do
    expect(described_class.active).to include(run)
    expect(run).to be_active

    run.update!(status: :ready)
    expect(described_class.active).not_to include(run)
    expect(run).not_to be_active
  end

  it 'keeps the run, without its work, when the work is deleted' do
    work.destroy

    expect(run.reload.work_id).to be_nil
  end

  it 'drops an item when its first page is deleted' do
    item = run.segmentation_items.create!(page: pages[0], title: 'Gone')

    pages[0].destroy
    expect(SegmentationItem.exists?(item.id)).to be(false)
  end
end
