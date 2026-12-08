require 'spec_helper'

# SEC-08: every MetadataController action requires the collection owner (or an admin).
# create and refresh used to read the collection id from params themselves, so no check ran
# and any signed-in user could import or refresh metadata in any collection. The id is now in
# the URL, ApplicationController loads @collection, and require_permission checks it.
describe MetadataController do
  include ActiveJob::TestHelper

  before do
    Current.user = owner
    clear_enqueued_jobs
  end

  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let(:original_metadata) { [{ label: 'Label', value: 'Value' }].to_json }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, original_metadata: original_metadata) }

  let!(:co_owner) { create(:unique_user, :owner).tap { |user| collection.owners << user } }
  let!(:stranger) { create(:unique_user) }
  let!(:admin) { create(:unique_user, :admin) }

  let(:csv_file) do
    result = Work::Metadata::ExportCsv.new(collection: collection, works: Work.where(id: work.id)).call
    temp_file = Tempfile.new(['metadata', '.csv'])
    temp_file.write(result.csv_string)
    temp_file.rewind
    Rack::Test::UploadedFile.new(temp_file.path, 'text/csv')
  end

  def import_csv(collection_ref, **options)
    post collection_metadata_create_path(collection_ref), params: { metadata: { file: csv_file } }, **options
  end

  def refresh(collection_ref, **options)
    post collection_metadata_refresh_path(collection_ref), **options
  end

  def expect_denied_signed_out
    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(dashboard_path)
  end

  def expect_denied_signed_in
    expect(response).to have_http_status(:see_other)
    expect(response).to redirect_to(collection_path(owner, collection))
    expect(flash[:error]).to eq(I18n.t('permission_denied'))
  end

  def import_jobs
    enqueued_jobs.select { |job| job['job_class'] == 'Work::Metadata::ImportCsvJob' }
  end

  def refresh_jobs
    enqueued_jobs.select { |job| job['job_class'] == 'Metadata::RefreshJob' }
  end

  def job_args(job)
    job['arguments'].first.except('_aj_ruby2_keywords').symbolize_keys
  end

  describe 'GET example' do
    it 'denies a signed-out user' do
      get collection_metadata_example_path(collection.id)

      expect_denied_signed_out
    end

    it 'denies a signed-in non-owner' do
      login_as stranger
      get collection_metadata_example_path(collection.id)

      expect_denied_signed_in
    end

    it 'sends the CSV to the owner, a co-owner and an admin' do
      [owner, co_owner, admin].each do |user|
        login_as user
        get collection_metadata_example_path(collection.id)

        expect(response).to have_http_status(:ok)
        expect(response.headers['Content-Disposition']).to include('fromthepage_work_metadata_export')
      end
    end
  end

  describe 'GET upload' do
    it 'denies a signed-out user' do
      get collection_metadata_upload_path(collection.id)

      expect_denied_signed_out
    end

    it 'denies a signed-in non-owner' do
      login_as stranger
      get collection_metadata_upload_path(collection.id)

      expect_denied_signed_in
    end

    it 'renders the form for the owner, posting to the collection' do
      login_as owner
      get collection_metadata_upload_path(collection.id)

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:upload)
      expect(response.body).to include(collection_metadata_create_path(collection.id))
    end

    it 'posts to the parent collection from a document set' do
      collection.update!(supports_document_sets: true)
      document_set = create(:document_set, collection_id: collection.id, owner_user_id: owner.id)
      login_as owner
      get collection_metadata_upload_path(document_set.slug)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(collection_metadata_create_path(collection.id))
    end
  end

  describe 'POST create' do
    it 'denies a signed-out user without enqueuing anything' do
      import_csv(collection.id)

      expect_denied_signed_out
      expect(import_jobs).to be_empty
    end

    it 'denies a signed-in non-owner without enqueuing anything' do
      login_as stranger
      import_csv(collection.id)

      expect_denied_signed_in
      expect(import_jobs).to be_empty
    end

    it 'does not let an owner of another collection import into this one' do
      other_owner = create(:unique_user, :owner)
      create(:collection, owner_user_id: other_owner.id)
      login_as other_owner
      import_csv(collection.id)

      expect_denied_signed_in
      expect(import_jobs).to be_empty
    end

    it 'lets the owner, a co-owner and an admin import' do
      [owner, co_owner, admin].each do |user|
        clear_enqueued_jobs
        login_as user
        import_csv(collection.id)

        expect(response).to redirect_to(edit_look_collection_path(owner, collection))
        expect(import_jobs.size).to eq(1)
        expect(job_args(import_jobs.first)).to include(collection_id: collection.id, user_id: user.id)
      end
    end

    it 'imports into the parent collection from a document set' do
      collection.update!(supports_document_sets: true)
      document_set = create(:document_set, collection_id: collection.id, owner_user_id: owner.id)
      login_as owner
      import_csv(document_set.slug)

      expect(response).to redirect_to(edit_look_collection_path(owner, collection))
      expect(job_args(import_jobs.first)).to include(collection_id: collection.id)
    end

    it 'answers JSON with a bare 401 / 403' do
      import_csv(collection.id, as: :json)
      expect(response).to have_http_status(:unauthorized)

      login_as stranger
      import_csv(collection.id, as: :json)
      expect(response).to have_http_status(:forbidden)

      expect(import_jobs).to be_empty
    end

    it 'no longer takes the collection from the form' do
      route = Rails.application.routes.recognize_path('/collection/metadata/create', method: :post)

      expect(route).not_to include(controller: 'metadata')
    end
  end

  describe 'POST refresh' do
    it 'denies a signed-out user without enqueuing anything' do
      refresh(collection.id)

      expect_denied_signed_out
      expect(refresh_jobs).to be_empty
    end

    it 'denies a signed-in non-owner without enqueuing anything' do
      login_as stranger
      refresh(collection.id)

      expect_denied_signed_in
      expect(refresh_jobs).to be_empty
    end

    it 'lets the owner, a co-owner and an admin refresh the collection' do
      [owner, co_owner, admin].each do |user|
        clear_enqueued_jobs
        login_as user
        refresh(collection.id)

        expect(response).to redirect_to(edit_look_collection_path(owner, collection))
        expect(job_args(refresh_jobs.first)).to include(id: collection.id, type: 'collection', user_id: user.id)
      end
    end

    it 'refreshes only the document set when given one' do
      collection.update!(supports_document_sets: true)
      document_set = create(:document_set, collection_id: collection.id, owner_user_id: owner.id)
      login_as owner
      refresh(document_set.slug)

      expect(response).to redirect_to(edit_look_collection_path(owner, collection))
      expect(job_args(refresh_jobs.first)).to include(id: document_set.id, type: 'document_set')
    end
  end

  # The legacy authorize_collection filter is skipped: it used to redirect before
  # require_permission ran, blocking the admin bypass on private collections.
  describe 'on a restricted collection' do
    before { collection.update!(visibility: :private) }

    it 'lets an admin who does not own it import' do
      login_as admin
      import_csv(collection.id)

      expect(import_jobs.size).to eq(1)
    end

    it 'denies a signed-in non-owner' do
      login_as stranger
      refresh(collection.id)

      expect(response).to have_http_status(:see_other)
      expect(flash[:error]).to eq(I18n.t('permission_denied'))
      expect(refresh_jobs).to be_empty
    end
  end
end
