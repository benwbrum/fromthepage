require 'spec_helper'

describe Segmentation::Lib::ResponseParser do
  def parse(text, range = 1..10)
    described_class.parse(text, range)
  end

  it 'returns items in page order with squished titles' do
    text = '{"items": [{"first_page": 5, "title": " Letter,\n 1862 "}, {"first_page": 1, "title": "Deed"}]}'

    expect(parse(text)).to eq([{ first_page: 1, title: 'Deed' }, { first_page: 5, title: 'Letter, 1862' }])
  end

  it 'reads the JSON object out of surrounding text and accepts page numbers as strings' do
    expect(parse("Here you go:\n{\"items\": [{\"first_page\": \"3\", \"title\": \"A\"}]}")).to eq([{ first_page: 3, title: 'A' }])
  end

  it 'drops pages outside the range and duplicate pages' do
    text = '{"items": [{"first_page": 2, "title": "A"}, {"first_page": 2, "title": "B"}, {"first_page": 11, "title": "C"}]}'

    expect(parse(text)).to eq([{ first_page: 2, title: 'A' }])
  end

  it 'keeps a blank title as nil and truncates long titles' do
    text = { items: [{ first_page: 1, title: '' }, { first_page: 2, title: 'x' * 2000 }] }.to_json

    first, second = parse(text)
    expect(first[:title]).to be_nil
    expect(second[:title].length).to eq(SegmentationItem::TITLE_LIMIT)
  end

  it 'rejects answers it cannot use' do
    ['not json', '{"first_pages": [1, 2]}', '{"items": [3]}', '{"items": [{"first_page": "<n>"}]}'].each do |text|
      expect { parse(text) }.to raise_error(described_class::InvalidResponse)
    end
  end
end
