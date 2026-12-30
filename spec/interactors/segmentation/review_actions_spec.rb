require 'spec_helper'

# Segmentation::Split, Merge and Retitle: the changes the owner makes on the split review screen
describe 'Segmentation review actions' do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:pages) { (1..4).map { |position| create(:page, work: work, position: position) } }
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :ready) }
  let!(:first) { run.segmentation_items.create!(page: pages[0], ai_title: 'First', title: 'First') }
  let!(:third) { run.segmentation_items.create!(page: pages[2], ai_title: 'Third', title: 'Third') }

  def titles
    run.items.map { |item| [item.page.position, item.title] }
  end

  describe Segmentation::Split do
    def split(page, title: nil, user: owner)
      described_class.new(run: run, user: user, page: page, title: title).call
    end

    it 'starts an untitled work of the owner’s own at a page' do
      result = split(pages[1])

      expect(result).to be_success
      expect(result.item).to have_attributes(page: pages[1], title: nil, title_source: 'manual', break_source: 'human')
      expect(titles).to eq([[1, 'First'], [2, nil], [3, 'Third']])
    end

    it 'brings back a merged AI break with its AI title' do
      Segmentation::Merge.new(run: run, user: owner, item: third).call

      result = split(pages[2])
      expect(result.item).to have_attributes(id: third.id, removed: false, title: 'Third', title_source: 'ai', break_source: 'ai')
    end

    it 'gives the new work a title when one is passed, to restore an earlier one' do
      third.update!(removed: true)

      expect(split(pages[2], title: 'Edited third').item).to have_attributes(title: 'Edited third', title_source: 'edited')
    end

    it 'refuses the first page, a page that already starts a work, and pages of other works' do
      expect(split(pages[0]).full_errors.message).to eq('The first page always starts a work')
      expect(split(pages[2]).full_errors.message).to eq('A work already starts on that page')
      other = create(:page, work: create(:work, collection: collection, pages: []), position: 1)
      expect(split(other).full_errors.message).to eq('That page is not in this work')
    end

    it 'refuses users who do not own the work, and runs no longer open for review' do
      expect(split(pages[1], user: create(:unique_user, :owner)).full_errors.message).to eq('Only the owner can review this split')

      run.update!(status: :discarded)
      expect(split(pages[1]).full_errors.message).to eq('These suggestions are no longer open for review')
    end
  end

  describe Segmentation::Merge do
    def merge(item)
      described_class.new(run: run, user: owner, item: item).call
    end

    it 'keeps a merged AI break as removed' do
      expect(merge(third)).to be_success

      expect(third.reload).to be_removed
      expect(titles).to eq([[1, 'First']])
    end

    it 'deletes a break the owner added' do
      added = Segmentation::Split.new(run: run, user: owner, page: pages[1]).call.item

      merge(added)
      expect(SegmentationItem.exists?(added.id)).to be(false)
    end

    it 'refuses an item merged since it was loaded' do
      stale = SegmentationItem.find(third.id)
      merge(third)

      expect(merge(stale).full_errors.message).to eq('That work is not part of this split')
      added = Segmentation::Split.new(run: run, user: owner, page: pages[1]).call.item
      stale_added = SegmentationItem.find(added.id)
      merge(added)
      expect(merge(stale_added).full_errors.message).to eq('That work is not part of this split')
    end

    it 'refuses the first work, removed items and other runs’ items' do
      expect(merge(first).full_errors.message).to eq('The first work has no work before it to join')

      third.update!(removed: true)
      expect(merge(third).full_errors.message).to eq('That work is not part of this split')
      other = create(:segmentation_run, work: work, user: owner, status: :discarded).segmentation_items.create!(page: pages[1])
      expect(merge(other).full_errors.message).to eq('That work is not part of this split')
    end
  end

  describe Segmentation::Retitle do
    def retitle(item, title)
      described_class.new(run: run, user: owner, item: item, title: title).call
    end

    it 'edits a title, and restores the AI draft' do
      expect(retitle(third, 'Edited').item).to have_attributes(title: 'Edited', title_source: 'edited')
      expect(retitle(third, 'Third').item).to have_attributes(title: 'Third', title_source: 'ai')
    end

    it 'leaves a blanked title for the owner to fill in' do
      expect(retitle(third, '').item).to have_attributes(title: nil, title_source: 'manual')
    end

    it 'refuses an item merged since it was loaded' do
      stale = SegmentationItem.find(third.id)
      Segmentation::Merge.new(run: run, user: owner, item: third).call

      expect(retitle(stale, 'x').full_errors.message).to eq('That work is not part of this split')
      expect(third.reload.title).to eq('Third')
    end

    it 'refuses removed items' do
      third.update!(removed: true)

      expect(retitle(third, 'x').full_errors.message).to eq('That work is not part of this split')
    end
  end
end
