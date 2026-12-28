require 'spec_helper'

# Creating the works a reviewed split proposes (#6161)
describe Segmentation::CreateWorks do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:scribe) { create(:unique_user) }
  let!(:collection) { create(:collection, :docset_enabled, owner_user_id: owner.id, works: []) }
  let(:metadata) { [{ label: 'Reel', value: '50409' }].to_json }
  let!(:work) do
    create(:work, collection: collection, owner_user_id: owner.id, pages: [], title: 'Reel 50409', identifier: 'C50409',
                  uploaded_filename: 'reel.pdf', original_metadata: metadata, restrict_scribes: true, supports_translation: true)
  end
  let!(:pages) { (1..6).map { |position| create(:page, work: work, position: position, title: "Frame #{position}") } }
  let!(:document_set) { create(:document_set, collection: collection, owner_user_id: owner.id, works: [work]) }
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :creating) }

  before do
    work.scribes << scribe
    run.segmentation_items.create!(page: pages[0], ai_title: 'Dodge v James', title: 'Dodge v James')
    run.segmentation_items.create!(page: pages[2], ai_title: 'Austin v Detchmendy', title: 'Austin v Detchmendy')
    run.segmentation_items.create!(page: pages[3], ai_title: 'Merged away', title: 'Merged away', removed: true)
    run.segmentation_items.create!(page: pages[4], title: 'Smith v Jones', break_source: :human, title_source: :manual)
  end

  def create_works
    described_class.new(run: run).call
  end

  def page_titles(work)
    work.reload.pages.map(&:title)
  end

  it 'keeps the first item in the original and creates a work for each later item' do
    result = create_works

    expect(result).to be_success
    original, second, third = result.works
    expect(original).to eq(work)
    expect([original, second, third].map { |w| w.reload.title }).to eq(['Dodge v James', 'Austin v Detchmendy', 'Smith v Jones'])
    expect(page_titles(original)).to eq(['Frame 1', 'Frame 2'])
    expect(page_titles(second)).to eq(['Frame 3', 'Frame 4'])
    expect(page_titles(third)).to eq(['Frame 5', 'Frame 6'])
    expect([original, second, third].map { |w| w.pages.map(&:position) }).to all(eq([1, 2]))
    expect(run.reload).to be_created
    expect(run.works_created_at).to be_present
    expect(run.created_works).to eq([original, second, third])
    expect(run.segmentation_items.kept.order(:id).map(&:work)).to eq([original, second, third])
    expect(original.work_statistic.reload.total_pages).to eq(2)
    expect(third.work_statistic.total_pages).to eq(2)
  end

  it 'gives new works the original’s settings, scribes, document sets and original metadata' do
    second = create_works.works.second.reload

    expect(second).to have_attributes(collection_id: collection.id, owner_user_id: owner.id, split_from_work_id: work.id,
                                      restrict_scribes: true, supports_translation: true, original_metadata: metadata,
                                      identifier: nil, uploaded_filename: nil)
    expect(second.scribes).to eq([scribe])
    expect(second.document_sets).to eq([document_set])
    expect(collection.reload.works_count).to eq(3)
  end

  it 'records where every work’s pages sat in the original, and snapshots the original' do
    original, second, third = create_works.works.map(&:reload)

    expect([original, second, third].map { |w| [w.segmentation_run_id, w.split_from_position, w.split_page_count] })
      .to eq([[run.id, 1, 2], [run.id, 3, 2], [run.id, 5, 2]])
    expect(third.split_original_positions).to eq(5..6)
    expect(run.reload).to have_attributes(source_work_id: work.id, source_title: 'Reel 50409', source_identifier: 'C50409',
                                          source_uploaded_filename: 'reel.pdf', source_page_count: 6)
  end

  it 'keeps the first split’s provenance when a split work is split again' do
    first_run = create(:segmentation_run, work: work, user: owner, status: :created)
    work.update!(segmentation_run_id: first_run.id, split_from_position: 11, split_page_count: 6)

    original, second, third = create_works.works.map(&:reload)
    expect([original, second, third].map { |w| [w.segmentation_run_id, w.split_from_position] })
      .to eq([[first_run.id, 11], [first_run.id, 13], [first_run.id, 15]])
  end

  it 'starts afresh when pages were added or deleted since the first split' do
    first_run = create(:segmentation_run, work: work, user: owner, status: :created)
    work.update!(segmentation_run_id: first_run.id, split_from_position: 11, split_page_count: 9)

    expect(create_works.works.map { |w| w.reload.split_from_position }).to eq([1, 3, 5])
    expect(work.reload.segmentation_run_id).to eq(run.id)
  end

  it 'joins pages added since the analysis to the work before them, and drops works whose first page is gone' do
    added = create(:page, work: work, position: 7, title: 'Added')
    pages[4].destroy

    original, second, third = create_works.works
    expect(third).to be_nil
    expect(page_titles(original)).to eq(['Frame 1', 'Frame 2'])
    expect(page_titles(second)).to eq(['Frame 3', 'Frame 4', 'Frame 6', added.title])
  end

  it 'moves the pages’ records with them and clears a featured page that moved' do
    note = create(:note, user: owner, collection: collection, work: work, page: pages[5])
    work.update_columns(featured_page: pages[4].id)

    third = create_works.works.third
    expect(note.reload.work_id).to eq(third.id)
    expect(work.reload.featured_page).to be_nil
  end

  it 'changes nothing if any work fails to save' do
    run.items.last.update_columns(title: 'X')

    result = create_works
    expect(result).not_to be_success
    expect(result.full_errors.message).to include('Title')
    expect(work.reload.title).to eq('Reel 50409')
    expect(work.pages.count).to eq(6)
    expect(Work.where(split_from_work_id: work.id)).to be_empty
    expect(run.reload).to be_creating
  end

  it 'refuses runs that are not creating, or whose work is gone' do
    run.update!(status: :ready)
    expect(create_works.full_errors.message).to eq('These works are not waiting to be created')

    run.update!(status: :creating, work: nil)
    expect(create_works.full_errors.message).to eq('The work for this split no longer exists')
  end
end
