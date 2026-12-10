require 'spec_helper'

describe Page::Create do
  let(:owner) { User.first }
  let(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:work) { create(:work, collection: collection) }

  let(:page_params) { { title: 'New page' } }

  let(:result) do
    described_class.new(work: work, page_params: page_params).call
  end

  it 'creates new page' do
    expect(result.success?).to be_truthy
    expect(result.page).to have_attributes(
      title: 'New page',
      work_id: work.id
    )
    expect(result.page.image.attached?).to be_falsey
  end

  context 'with valid image' do
    let(:file_path) { Rails.root.join('test_data/images/pages/sanskrit.jpg') }
    let(:file_type) { 'image/jpeg' }
    let(:page_params) do
      {
        title: 'New page',
        image: Rack::Test::UploadedFile.new(file_path, file_type)
      }
    end

    it 'saves the image under public/images by default' do
      stub_const('ACTIVE_STORAGE_ENABLED', false)

      expect(result.success?).to be_truthy
      expect(result.page.image.attached?).to be_falsey

      path = Rails.root.join('public/images/working/upload', "#{result.page.id}.jpg").to_s
      expect(result.page.reload).to have_attributes(
        title: 'New page',
        work_id: work.id,
        base_image: path,
        base_width: 1581,
        base_height: 570
      )
      expect(FileUtils.identical?(path, file_path)).to be_truthy
      expect(result.page.thumbnail_url).to end_with("/images/working/upload/#{result.page.id}_thumb.jpg")
    ensure
      FileUtils.rm_f([path, result.page.thumbnail_filename]) if path
    end

    it 'attaches the image when ActiveStorage is set up' do
      stub_const('ACTIVE_STORAGE_ENABLED', true)

      expect(result.success?).to be_truthy
      expect(result.page).to have_attributes(
        title: 'New page',
        work_id: work.id,
        base_image: ''
      )
      expect(result.page.image.attached?).to be_truthy
    end
  end

  context 'with a file that only claims to be an image' do
    let(:page_params) do
      {
        title: 'New page',
        image: Rack::Test::UploadedFile.new(Rails.root.join('test_data/transcripts/sanskrit.txt'), 'image/jpeg')
      }
    end

    it 'does not save it under public/images' do
      stub_const('ACTIVE_STORAGE_ENABLED', false)
      expect(Page::Lib::LocalImage).not_to receive(:store)

      expect(result.success?).to be_falsey
      expect(result.page.errors).to include(:base_image)
    end
  end

  context 'with invalid image' do
    let(:file_path) { Rails.root.join('test_data/transcripts/sanskrit.txt') }
    let(:file_type) { 'text/plain' }
    let(:page_params) do
      {
        title: 'New page',
        image: Rack::Test::UploadedFile.new(file_path, file_type)
      }
    end

    it 'fails to create new page' do
      expect(result.success?).to be_falsey

      expect(result.page.persisted?).to be_falsey
      expect(result.page.errors).to include(:base_image)
    end
  end
end
