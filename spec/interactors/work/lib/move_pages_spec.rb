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

  it 'gives the target its own copy of the Internet Archive source, for the leaves that moved' do
    ia_work = IaWork.create!(work: work, book_id: 'reel50409')
    leaves = pages.first(2).each_with_index.map { |page, index| IaLeaf.create!(ia_work: ia_work, page: page, leaf_number: index + 1) }

    described_class.perform(pages: [pages[1]], to: target)
    expect(target.reload.ia_work).to have_attributes(book_id: 'reel50409')
    expect(target.ia_work.id).not_to eq(ia_work.id)
    expect(leaves.map { |leaf| leaf.reload.ia_work_id }).to eq([ia_work.id, target.ia_work.id])
    expect(pages[1].reload.work.ia_work.book_id).to eq('reel50409')

    other = create(:work, collection: collection, pages: [])
    expect { described_class.perform(pages: [pages[2]], to: other) }.not_to change(IaWork, :count)
  end

  it 'queues the moved pages’ search updates only when search is enabled, without failing the move' do
    stub_const('ELASTIC_ENABLED', true)
    expect { described_class.reindex([pages[0].id], user: owner) }.to have_enqueued_job(Elasticsearch::ReindexPagesJob).with(user_id: owner.id, page_ids: [pages[0].id])

    allow(Elasticsearch::ReindexPagesJob).to receive(:perform_later).and_raise(StandardError, 'queue down')
    expect { described_class.reindex([pages[0].id], user: owner) }.not_to raise_error

    stub_const('ELASTIC_ENABLED', false)
    expect(Elasticsearch::ReindexPagesJob).not_to receive(:perform_later)
    described_class.reindex([pages[0].id], user: owner)
  end

  it 'reindexes from the job' do
    stub_const('ELASTIC_ENABLED', true)
    expect(PagesIndex).to receive(:import).with([pages[0].id])
    Elasticsearch::ReindexPagesJob.perform_now(user_id: owner.id, page_ids: [pages[0].id])

    stub_const('ELASTIC_ENABLED', false)
    expect(PagesIndex).not_to receive(:import)
    Elasticsearch::ReindexPagesJob.perform_now(user_id: owner.id, page_ids: [pages[0].id])
  end
end
