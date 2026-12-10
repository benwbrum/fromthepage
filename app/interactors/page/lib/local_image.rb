# Keeps page images as plain files under public/images, the default when
# ActiveStorage isn't set up (see ACTIVE_STORAGE_ENABLED).
module Page::Lib::LocalImage
  UPLOAD_DIR = Rails.root.join('public', 'images', 'working', 'upload').freeze
  IMPORT_DIR = Rails.root.join('public', 'images', 'uploaded').freeze

  module_function

  # Copies source to destination and points the page at it. Doesn't save the page.
  def store(page:, source:, destination:)
    destination = destination.to_s

    FileUtils.mkdir_p(File.dirname(destination))
    FileUtils.cp(source.to_s, destination)
    FileUtils.chmod('u=wr,go=r', destination)

    page.base_image = destination
    refresh(page: page, path: destination)
  end

  # Rotates the page's file in place. Doesn't save the page.
  def rotate(page:, orientation:)
    path = path_for(page)

    # Bake the EXIF rotation into the pixels, or exports ignore it
    image = Magick::Image.read(path).first.auto_orient
    image.strip!
    image.rotate(orientation.to_i).write(path)

    refresh(page: page, path: path)
  end

  # base_image may hold an absolute path from another server or release
  def path_for(page)
    Rails.root.join('public', page.base_image.sub(%r{\A.*public/}, '').delete_prefix('/')).to_s
  end

  # The thumbnail is rebuilt from the new file the next time it's needed
  def refresh(page:, path:)
    FileUtils.rm_f(page.thumbnail_filename)

    image = Magick::Image.ping(path).first
    page.base_width = image.columns
    page.base_height = image.rows
  end
end
