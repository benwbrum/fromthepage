require 'spec_helper'

describe Segmentation::Lib::MetadataQueue do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:works) { Array.new(3) { |i| create(:work, collection: collection, owner_user_id: owner.id, pages: [], title: "Work #{i}") } }
  let!(:run) { create(:segmentation_run, work: works[0], user: owner, status: :created) }
  let(:queue) { described_class.new(run) }

  before do
    works.each { |work| run.segmentation_items.create!(page: create(:page, work: work), title: work.title, work: work) }
  end

  describe '.for' do
    it 'finds the queue of a created split in the collection for its owner' do
      expect(described_class.for(run.id, user: owner, collection: collection).run).to eq(run)
    end

    it 'finds nothing for another user, another collection or a split not created yet' do
      expect(described_class.for(run.id, user: create(:unique_user), collection: collection)).to be_nil
      expect(described_class.for(run.id, user: owner, collection: create(:collection, owner_user_id: owner.id))).to be_nil
      expect(described_class.for(run.id, user: nil, collection: collection)).to be_nil
      run.update!(status: :ready)
      expect(described_class.for(run.id, user: owner, collection: collection)).to be_nil
    end
  end

  describe '#next_after' do
    it 'takes the next work not done, wrapping round to the start' do
      works[1].update!(description_status: Work::DescriptionStatus::DESCRIBED)
      expect(queue.next_after(works[0])).to eq(works[2])
      expect(queue.next_after(works[2])).to eq(works[0])
    end

    it 'counts a work never given a description status as not done' do
      works[0].update_columns(description_status: nil)
      works[2].update!(description_status: Work::DescriptionStatus::NEEDS_REVIEW)
      expect(queue.next_after(works[1])).to eq(works[0])
      expect(queue.done).to contain_exactly(works[2])
    end

    it 'finds nothing once every other work is done' do
      works.drop(1).each { |work| work.update!(description_status: Work::DescriptionStatus::DESCRIBED) }
      expect(queue.next_after(works[0])).to be_nil
    end
  end

  it 'counts each work\'s pages' do
    create(:page, work: works[1])
    expect(queue.page_counts(works)).to eq(works[0].id => 1, works[1].id => 2, works[2].id => 1)
  end
end
