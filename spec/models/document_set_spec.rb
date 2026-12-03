require 'spec_helper'

describe DocumentSet do
  before :each do
    DatabaseCleaner.start
  end
  after :each do
    DatabaseCleaner.clean
  end
  describe '#set_next_untranscribed_page' do
    let(:collection) { create(:collection, works: []) }
    let(:work) { create(:work, collection_id: collection.id) }
    it "sets nil with no works" do
      docset = create(:document_set)
      docset.set_next_untranscribed_page
      expect(docset.next_untranscribed_page).to eq(nil)
    end
    it "sets to untranscribed page in work" do
      page = create(:page, work_id: work.id)
      docset = create(:document_set, works: [work])

      work.set_next_untranscribed_page
      expect(work.next_untranscribed_page).to eq(page)

      docset.set_next_untranscribed_page
      expect(docset.next_untranscribed_page).to eq(page)
    end
    it "sets to nil for no works with untranscribed pages" do
      create(:page, work_id: work.id, status: :transcribed)
      docset = create(:document_set, works: [work])

      work.set_next_untranscribed_page
      expect(work.next_untranscribed_page).to eq(nil)

      docset.set_next_untranscribed_page
      expect(docset.next_untranscribed_page).to eq(nil)
    end
    it "sets to NUP of work with least complete" do
      create(:page, work_id: work.id, status: :transcribed)
      work_incomplete = create(:work, collection_id: collection.id)
      page_incomplete = create(:page, status: :new, work_id: work_incomplete.id)
      create(:page, status: :transcribed, work_id: work_incomplete.id)

      docset = create(:document_set, works: [work, work_incomplete])

      work.save!
      work_incomplete.save!

      docset.set_next_untranscribed_page
      expect(docset.next_untranscribed_page).to eq(page_incomplete)
    end
  end

  describe 'next_untranscribed_page updates when works are added or removed' do
    let(:collection) { create(:collection, works: []) }
    let(:work) { create(:work, collection_id: collection.id) }

    it "updates next_untranscribed_page when a work with untranscribed pages is added" do
      page = create(:page, work_id: work.id, status: :new)
      work.set_next_untranscribed_page

      docset = create(:document_set, collection_id: collection.id, owner_user_id: collection.owner.id)
      expect(docset.next_untranscribed_page).to be_nil

      work.document_sets << docset
      docset.reload

      expect(docset.next_untranscribed_page).to eq(page)
    end

    it "updates next_untranscribed_page when a work is removed from the document set" do
      page = create(:page, work_id: work.id, status: :new)
      work.set_next_untranscribed_page

      docset = create(:document_set, collection_id: collection.id, owner_user_id: collection.owner.id, works: [work])
      docset.set_next_untranscribed_page
      expect(docset.next_untranscribed_page).to eq(page)

      DocumentSetWork.where(document_set: docset, work: work).destroy_all
      docset.reload

      expect(docset.next_untranscribed_page).to be_nil
    end
  end
end
