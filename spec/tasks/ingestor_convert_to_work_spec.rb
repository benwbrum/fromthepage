require 'spec_helper'
require 'rake'

describe 'ingestor convert_to_work' do
  before(:all) do
    Rake.application = Rake::Application.new
    Rails.application.load_tasks
  end

  let(:owner) { create(:unique_user, :owner) }
  let(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:document_upload) { DocumentUpload.new(user: owner, collection: collection) }
  let(:import_dir) { Dir.mktmpdir }
  let(:work) { Work.find(TOPLEVEL_BINDING.receiver.send(:convert_to_work, document_upload, import_dir)) }

  before do
    allow($stdout).to receive(:write)
    ['2.jpg', '10.jpg'].each do |name|
      FileUtils.cp(Rails.root.join('test_data/images/pages/sanskrit.jpg'), File.join(import_dir, name))
    end
  end

  after { FileUtils.remove_entry(import_dir) }

  it 'copies page images under public/images by default' do
    stub_const('ACTIVE_STORAGE_ENABLED', false)
    work_dir = Rails.root.join('public/images/uploaded', work.id.to_s)

    expect(work.pages.map(&:base_image)).to eq([work_dir.join('2.jpg').to_s, work_dir.join('10.jpg').to_s])
    expect(work.pages.map { |page| page.image.attached? }).to eq([false, false])
    expect(work.pages.first).to have_attributes(base_width: 1581, base_height: 570)
    expect(work.pages.map { |page| File.exist?(page.base_image) }).to eq([true, true])
  ensure
    FileUtils.rm_rf(work_dir) if work_dir
  end

  it 'attaches page images when ActiveStorage is set up' do
    stub_const('ACTIVE_STORAGE_ENABLED', true)

    expect(work.pages.map { |page| page.image.attached? }).to eq([true, true])
    expect(work.pages.map(&:base_image)).to eq(['', ''])
  end
end
