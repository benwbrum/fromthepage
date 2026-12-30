require 'spec_helper'

describe SegmentationItem do
  let(:item) { described_class.new(ai_title: 'Moses Austin v Pascal Detchmendy') }

  describe '#assign_title' do
    it 'keeps the AI source while the title matches the AI draft' do
      item.assign_title('  Moses Austin   v Pascal Detchmendy ')

      expect(item).to have_attributes(title: 'Moses Austin v Pascal Detchmendy', title_source: 'ai')
    end

    it 'marks a changed title as edited' do
      item.assign_title('Moses Austin v Pascal Detchmandy')

      expect(item.title_source).to eq('edited')
    end

    it 'marks a blank title, or one where the AI had none, as manual' do
      item.assign_title(' ')
      expect(item).to have_attributes(title: nil, title_source: 'manual')

      item.ai_title = nil
      item.assign_title('Letter')
      expect(item).to have_attributes(title: 'Letter', title_source: 'manual')
    end

    it 'cuts titles to the column limit' do
      item.assign_title('x' * 2000)

      expect(item.title.length).to eq(described_class::TITLE_LIMIT)
    end
  end

  it 'describes itself for the review screen' do
    item.assign_title('Letter')

    expect(item.review_json).to include(title: 'Letter', ai_title: 'Moses Austin v Pascal Detchmendy', title_source: 'edited', break_source: 'ai')
  end
end
