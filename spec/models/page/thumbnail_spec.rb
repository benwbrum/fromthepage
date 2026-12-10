require 'spec_helper'

# Runs the real image processor, so gem updates that break thumbnails are caught
describe Page do
  let(:collection) { create(:collection) }
  let(:page) { create(:page, :with_image, work: create(:work, collection: collection, owner_user_id: collection.owner_user_id)) }

  it 'generates a thumbnail at most 400 pixels high from an uploaded image' do
    variant = page.image.variant(resize_to_limit: [nil, 400]).processed
    thumbnail = Magick::Image.from_blob(variant.image.download).first

    expect(thumbnail.format).to eq('JPEG')
    expect(thumbnail.rows).to eq(400)
  end

  it 'reads the size of an uploaded image' do
    original = Magick::Image.ping(Rails.root.join('test_data/images/pages/sanskrit.jpg').to_s).first
    page.image.analyze

    expect(page.image.metadata).to include('width' => original.columns, 'height' => original.rows)
  end
end
