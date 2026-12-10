require 'spec_helper'

describe Page::Update do
  let(:owner) { User.first }
  let(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:work) { create(:work, collection: collection) }
  let(:work_statistic) { create(:work_statistic, work: work) }
  let!(:page) { create(:page, :with_image, title: 'Original title', work: work, status: :blank) }
  let(:page_params) { { title: 'Updated title', status: :new, translation_status: :new } }

  let(:result) do
    described_class.new(page: page, page_params: page_params).call
  end

  it 'updates page' do
    expect(result.success?).to be_truthy
    expect(result.page).to have_attributes(
      title: 'Updated title',
      work_id: work.id,
      status: 'new',
      translation_status: 'new'
    )
  end

  context 'with valid image' do
    let(:file_path) { Rails.root.join('test_data/images/pages/sanskrit.jpg') }
    let(:file_type) { 'image/jpeg' }
    let(:page_params) do
      {
        title: 'Updated title',
        image: Rack::Test::UploadedFile.new(file_path, file_type)
      }
    end

    it 'updates page' do
      stub_const('ACTIVE_STORAGE_ENABLED', true)

      expect(result.success?).to be_truthy
      expect(result.page).to have_attributes(
        title: 'Updated title',
        work_id: work.id,
        status: 'new',
        translation_status: 'new'
      )
      expect(result.page.image.attached?).to be_truthy
    end

    it 'replaces an earlier attachment with a file under public/images when ActiveStorage is off' do
      stub_const('ACTIVE_STORAGE_ENABLED', false)
      path = Rails.root.join('public/images/working/upload', "#{page.id}.jpg").to_s

      expect(page.image.attached?).to be_truthy
      expect(result.success?).to be_truthy

      updated = Page.find(page.id)
      expect(updated.image.attached?).to be_falsey
      expect(updated.base_image).to eq(path)
      expect(File.exist?(path)).to be_truthy
    ensure
      FileUtils.rm_f(path)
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

    it 'fails to update page' do
      expect(result.success?).to be_falsey

      expect(result.page.errors).to include(:base_image)
    end
  end
end
