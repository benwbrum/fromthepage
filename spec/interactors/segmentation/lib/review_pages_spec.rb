require 'spec_helper'

describe Segmentation::Lib::ReviewPages do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:work) { create(:work, collection: create(:collection, owner_user_id: owner.id, works: []), owner_user_id: owner.id, pages: []) }
  let!(:second) { create(:page, work: work, position: 2, title: 'Two') }
  let!(:first) { create(:page, work: work, position: 1, title: 'One') }

  it 'lists the work’s pages in order' do
    expect(described_class.pages(work)).to eq([{ id: first.id, title: 'One' }, { id: second.id, title: 'Two' }])
  end

  it 'leaves out a thumbnail that cannot be built' do
    allow(first).to receive(:thumbnail_url).and_raise(Errno::ENOENT)

    expect(described_class.thumbnail_url(first)).to be_nil
  end

  it 'asks a IIIF image service for a readable size' do
    ScCanvas.create!(page: first, sc_service_id: 'https://iiif.example.org/image/abc/', sc_resource_id: 'https://iiif.example.org/abc.jpg')

    expect(described_class.preview_url(first.reload)).to eq('https://iiif.example.org/image/abc/full/!1600,1600/0/default.jpg')
  end

  it 'asks an Image API 1 service for its native quality' do
    ScCanvas.create!(page: first, sc_service_id: 'https://iiif.example.org/image/abc', sc_service_context: 'http://iiif.io/api/image/1/context.json')

    expect(described_class.preview_url(first.reload)).to eq('https://iiif.example.org/image/abc/full/!1600,1600/0/native.jpg')
  end

  it 'uses the canvas image when there is no image service' do
    ScCanvas.create!(page: first, sc_resource_id: 'https://iiif.example.org/abc.jpg')

    expect(described_class.preview_url(first.reload)).to eq('https://iiif.example.org/abc.jpg')
  end

  it 'falls back to the thumbnail when the image cannot be found' do
    allow(first).to receive(:image_url_for_download).and_raise(StandardError)
    allow(first).to receive(:thumbnail_url).and_return('/thumbs/one.jpg')

    expect(described_class.preview_url(first)).to eq('/thumbs/one.jpg')
  end

  it 'gives the selected page’s image and AI text' do
    create(:ai_transcription, page_id: first.id, status: :finished, source_text: 'Dear Mother,')
    allow(described_class).to receive(:preview_url).and_return('/big.jpg')

    expect(described_class.page_details(first.reload)).to eq({ id: first.id, title: 'One', image: '/big.jpg', text: 'Dear Mother,' })
  end
end
