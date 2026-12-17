require 'spec_helper'
require 'rake'
require 'fileutils'

RSpec.describe 'Collection Copy Rake Task' do
  before(:all) do
    Rake.application.rake_require 'tasks/collection_copy'
    Rake::Task.define_task(:environment)
  end

  let!(:owner) { create(:unique_user, :owner) }
  let(:source_collection) { create(:collection, owner_user_id: owner.id) }
  let(:target_collection) { create(:collection, owner_user_id: owner.id) }
  let(:source_work) { create(:work, collection: source_collection, owner_user_id: owner.id) }

  describe 'copy_page_image_files' do
    let(:task) { Rake::Task['fromthepage:copy:collection'] }

    context 'when source page has uploaded image file (legacy)' do
      let(:source_page) { create(:page, :with_legacy_image, work: source_work) }
      let(:target_work) { create(:work, collection: target_collection, owner_user_id: owner.id) }
      let(:target_page) { create(:page, work: target_work) }

      it 'copies the base image file under public/images by default' do
        stub_const('ACTIVE_STORAGE_ENABLED', false)
        path = Rails.root.join('public/images/working/upload', "#{target_page.id}.jpg").to_s

        CollectionCopyHelper.copy_page_image_files(source_page, target_page)

        target_page.reload
        expect(target_page.image.attached?).to be_falsey
        expect(target_page.base_image).to eq(path)
        expect(File.exist?(path)).to be_truthy
      ensure
        FileUtils.rm_f(path)
      end

      it 'does not keep the source shrink_factor, since scaled copies are not copied' do
        stub_const('ACTIVE_STORAGE_ENABLED', false)
        source_page.update_columns(shrink_factor: 2)
        path = Rails.root.join('public/images/working/upload', "#{target_page.id}.jpg").to_s
        target_page.update_columns(shrink_factor: 2)

        CollectionCopyHelper.copy_page_image_files(source_page, target_page)

        expect(target_page.reload.shrink_factor).to eq(0)
      ensure
        FileUtils.rm_f(path)
      end

      it 'copies the base image file to active_storage when it is set up' do
        stub_const('ACTIVE_STORAGE_ENABLED', true)

        # Call the helper method directly
        CollectionCopyHelper.copy_page_image_files(source_page, target_page)

        target_page.reload

        expect(target_page.image.attached?).to be_truthy
      end
    end

    context 'when source page has uploaded image file' do
      let(:source_page) { create(:page, :with_image, work: source_work) }
      let(:target_work) { create(:work, collection: target_collection, owner_user_id: owner.id) }
      let(:target_page) { create(:page, work: target_work) }

      it 'copies the base image file to active_storage' do
        stub_const('ACTIVE_STORAGE_ENABLED', true)

        # Call the helper method directly
        CollectionCopyHelper.copy_page_image_files(source_page, target_page)

        target_page.reload

        expect(target_page.image.attached?).to be_truthy
      end

      it 'attaches the source image even when ActiveStorage is off' do
        stub_const('ACTIVE_STORAGE_ENABLED', false)

        CollectionCopyHelper.copy_page_image_files(source_page, target_page)

        target_page.reload
        expect(target_page.image.attached?).to be_truthy
        expect(target_page.image.blob).to eq(source_page.image.blob)
      end
    end

    context 'when source page has no base_image' do
      let(:source_page) { create(:page, work: source_work) }
      let(:target_work) { create(:work, collection: target_collection, owner_user_id: owner.id) }
      let(:target_page) { create(:page, work: target_work) }

      it 'does not attempt to copy files' do
        original_base_image = target_page.base_image

        CollectionCopyHelper.copy_page_image_files(source_page, target_page)

        target_page.reload

        # Base image should not be changed
        expect(target_page.image.attached?).to be_falsey
      end
    end
  end
end
