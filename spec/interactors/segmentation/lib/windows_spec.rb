require 'spec_helper'

describe Segmentation::Lib::Windows do
  describe '.plan' do
    def layout(page_count)
      described_class.plan(page_count).map { |w| [w.core, w.seen] }
    end

    it 'sends a work that fits one core plus its context as one window' do
      expect(layout(630)).to eq([[1..630, 1..630]])
    end

    it 'splits a longer work into cores with context on each side' do
      expect(layout(1125)).to eq([[1..600, 1..630], [601..1125, 571..1125]])
    end

    it 'folds a short last core into the window before it' do
      expect(layout(1250)).to eq([[1..600, 1..630], [601..1250, 571..1250]])
    end

    it 'keeps a last core of at least a third of a window on its own' do
      expect(layout(1400)).to eq([[1..600, 1..630], [601..1200, 571..1230], [1201..1400, 1171..1400]])
    end

    it 'plans no windows for an empty work' do
      expect(layout(0)).to eq([])
    end
  end

  describe '.stitch' do
    it 'keeps each window’s items in its own core, in page order' do
      left, right = described_class.plan(1125)
      answers = [
        [left, [{ first_page: 1, title: 'A' }, { first_page: 590, title: 'B' }, { first_page: 610, title: 'left C' }]],
        [right, [{ first_page: 580, title: 'right B' }, { first_page: 610, title: 'C' }, { first_page: 900, title: 'D' }]]
      ]

      expect(described_class.stitch(answers)).to eq([
        { first_page: 1, title: 'A' }, { first_page: 590, title: 'B' },
        { first_page: 610, title: 'C' }, { first_page: 900, title: 'D' }
      ])
    end
  end
end
