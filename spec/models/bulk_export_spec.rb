require 'spec_helper'

describe BulkExport do
  let(:collection) { create(:collection) }
  let(:user) { create(:user) }

  describe '#export_to_zip' do
    let(:collection) { create(:collection, :docset_enabled) }
    let(:document_set) { create(:document_set, collection: collection, owner: collection.owner) }
    let(:bulk_export) do
      create(:bulk_export, collection: collection, document_set: document_set, user: collection.owner, work_metadata_csv: true)
    end

    around { |example| DatabaseCleaner.cleaning { example.run } }

    after { bulk_export.clean_zip_file }

    it 'includes only works in the document set in the work metadata CSV' do
      included_work = collection.works.first
      document_set.works << included_work

      bulk_export.export_to_zip

      bulk_export.output.open do |file|
        Zip::File.open(file.path) do |zip|
          csv = CSV.parse(zip.read('work_metadata.csv'), headers: true)
          expect(csv['*FromThePage ID*']).to eq([included_work.id.to_s])
        end
      end
    end
  end

  describe '#downloadable?' do
    context 'when output is attached via Active Storage' do
      let(:bulk_export) { create(:bulk_export, :finished, collection_id: collection.id, user_id: user.id) }

      before do
        bulk_export.output.attach(
          io: StringIO.new('fake zip content'),
          filename: 'export.zip',
          content_type: 'application/zip'
        )
      end

      it 'returns true' do
        expect(bulk_export.downloadable?).to be true
      end
    end

    context 'when legacy zip file exists on disk' do
      let(:bulk_export) { create(:bulk_export, :finished, collection_id: collection.id, user_id: user.id) }

      before do
        FileUtils.mkdir_p(bulk_export.zip_file_path)
        FileUtils.touch(bulk_export.zip_file_name)
      end

      after do
        File.delete(bulk_export.zip_file_name) if File.exist?(bulk_export.zip_file_name)
      end

      it 'returns true' do
        expect(bulk_export.downloadable?).to be true
      end
    end

    context 'when neither Active Storage attachment nor legacy zip file exists' do
      let(:bulk_export) { create(:bulk_export, :finished, collection_id: collection.id, user_id: user.id) }

      it 'returns false' do
        expect(bulk_export.downloadable?).to be false
      end
    end

    context 'when export has been cleaned' do
      let(:bulk_export) { create(:bulk_export, :cleaned, collection_id: collection.id, user_id: user.id) }

      it 'returns false' do
        expect(bulk_export.downloadable?).to be false
      end
    end
  end
end
