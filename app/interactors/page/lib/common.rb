module Page::Lib::Common
  def process_uploaded_file(image_file)
    unless Page::ACCEPTED_FILE_TYPES.include?(uploaded_content_type(image_file))
      error_msg = I18n.t('errors.unsupported_file_type')
      @page.errors.add(:base_image, error_msg)
      raise StandardError, error_msg
    end

    if ACTIVE_STORAGE_ENABLED
      @page.image.attach(image_file)
      @page.save!
    else
      store_local_image(image_file)
    end
  rescue StandardError => e
    context.errors = e.message
    context.fail!
  end

  private

  def uploaded_content_type(image_file)
    return image_file.content_type if ACTIVE_STORAGE_ENABLED

    # The file will be served from public/, so check its contents, not what the browser says it is
    Marcel::MimeType.for(Pathname.new(image_file.path))
  end

  def store_local_image(image_file)
    Page::Lib::LocalImage.store(
      page: @page,
      source: image_file.path,
      destination: Page::Lib::LocalImage::UPLOAD_DIR.join("#{@page.id}.jpg")
    )
    @page.save!

    # An attachment from when ActiveStorage was on would hide the new file
    @page.image.purge_later if @page.image.attached?
  end
end
