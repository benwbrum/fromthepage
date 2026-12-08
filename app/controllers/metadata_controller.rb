class MetadataController < ApplicationController
  enforce_permission_checks
  # Every action calls require_permission, so the legacy visibility filter only gets in the
  # way: it runs first, and it would redirect admins before the check.
  skip_before_action :authorize_collection

  layout false

  # @collection is loaded from params[:collection_id] by ApplicationController. It can be a
  # Collection or a DocumentSet. A missing or unknown collection_id leaves it nil, which
  # require_permission denies.

  def example
    require_permission(:collection_owner, @collection)

    result = Work::Metadata::ExportCsv.new(collection: @collection, works: @collection.works).call

    send_data(
      result.csv_string,
      filename: "fromthepage_work_metadata_export_#{@collection.id}_#{Time.now.utc.iso8601}.csv"
    )
  end

  def upload
    require_permission(:collection_owner, @collection)

    # Modal upload. Imports always go into a collection, so a document set posts its parent's id.
    @import_collection = @collection.is_a?(DocumentSet) ? @collection.collection : @collection
  end

  def create
    require_permission(:collection_owner, @collection)

    # Metadata is imported per collection, so a document set imports into its parent collection.
    collection = @collection.is_a?(DocumentSet) ? @collection.collection : @collection
    uploaded_io = params[:metadata]['file']

    import_dir = Rails.root.join('tmp', 'import_csv')
    FileUtils.mkdir_p(import_dir)

    ext       = File.extname(uploaded_io.original_filename)
    filename  = "#{Time.current.to_i}#{ext}"
    metadata_file_path = import_dir.join(filename)

    File.open(metadata_file_path, 'wb') do |f|
      f.write(uploaded_io.read)
    end

    Work::Metadata::ImportCsvJob.perform_later(
      metadata_file_path: metadata_file_path.to_s,
      collection_id: collection.id,
      user_id: current_user.id
    )

    flash[:alert] = t('.is_processing')
    ajax_redirect_to edit_look_collection_path(collection.owner, collection)
  end

  def refresh
    require_permission(:collection_owner, @collection)

    # A document set refreshes only its own works; the settings page is in its parent collection.
    if @collection.is_a?(DocumentSet)
      Metadata::RefreshJob.perform_later(id: @collection.id, type: 'document_set', user_id: current_user.id)
      collection = @collection.collection
    else
      Metadata::RefreshJob.perform_later(id: @collection.id, type: 'collection', user_id: current_user.id)
      collection = @collection
    end

    # TODO: Use turbo_stream redirect when #4174 is merged
    flash[:notice] = t('.is_processing')
    ajax_redirect_to edit_look_collection_path(collection.owner, collection)
  end
end
