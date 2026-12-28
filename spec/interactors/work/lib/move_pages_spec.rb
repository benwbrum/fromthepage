require 'spec_helper'

describe Work::Lib::MovePages do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:target) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:pages) { (1..4).map { |position| create(:page, work: work, position: position) } }

  it 'moves pages and their records, numbering them in order, then renumbers what is left' do
    deed = create(:deed, user: owner, collection: collection, work: work, page: pages[2])

    expect(described_class.perform(pages: [pages[1], pages[2]], to: target)).to eq([pages[1].id, pages[2].id])
    expect(target.pages.reload.map { |page| [page.id, page.position] }).to eq([[pages[1].id, 1], [pages[2].id, 2]])
    expect(deed.reload.work_id).to eq(target.id)

    described_class.renumber(work)
    expect(work.pages.reload.map { |page| [page.id, page.position] }).to eq([[pages[0].id, 1], [pages[3].id, 2]])
  end

  it 'reindexes moved pages only when search is enabled' do
    stub_const('ELASTIC_ENABLED', true)
    expect(PagesIndex).to receive(:import).with([pages[0].id])
    described_class.reindex([pages[0].id])

    stub_const('ELASTIC_ENABLED', false)
    expect(PagesIndex).not_to receive(:import)
    described_class.reindex([pages[0].id])
  end
end
