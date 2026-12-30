require 'spec_helper'

describe Segmentation::Lib::PromptBuilder do
  let(:pages) { [[1, 'Dear Sir'], [2, 'Yours truly']] }

  it 'puts each page under its number, then the question last' do
    parts = described_class.new(pages: pages, total_pages: 2, instructions: 'Title pattern: <date>').parts

    expect(parts[0..1]).to eq([{ text: "# 1\n\nDear Sir\n" }, { text: "# 2\n\nYours truly\n" }])
    question = parts.last[:text]
    expect(question).to start_with(described_class::HEAD)
    expect(question).to include("<instructions>\nTitle pattern: <date>\n</instructions>")
    expect(question).to include(described_class::RULES)
    expect(question).to end_with(described_class::ANSWER)
  end

  it 'uses the default instructions when none are given' do
    question = described_class.new(pages: pages, total_pages: 2, instructions: ' ').question

    expect(question).to include(described_class::DEFAULT_INSTRUCTIONS)
  end

  it 'says where a window sits in a longer work' do
    middle = described_class.new(pages: [[571, 'a'], [572, 'b']], total_pages: 1125).question
    first = described_class.new(pages: [[1, 'a'], [2, 'b']], total_pages: 1125).question

    expect(middle).to start_with('These are pages 571–572 of a folder of 1125 pages. Page 571 may continue an item ' \
                                 'that began on an earlier page; include it only if it begins a new item. ' \
                                 'The last item may continue after page 572.')
    expect(first).to start_with('These are pages 1–2 of a folder of 1125 pages. The last item may continue after page 2.')
  end
end
