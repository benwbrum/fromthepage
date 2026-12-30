# The pages of a work being reviewed for splitting (#6161), as the review screen needs them: every page up front,
# and a thumbnail, a larger image and the AI text one page at a time. Signing every thumbnail URL up front took
# over a second for a 1,125-page reel, so the screen asks for each thumbnail as it scrolls into view.
module Segmentation::Lib::ReviewPages
  module_function

  PREVIEW_SIZE = 1600
  IIIF_IMAGE_API_1 = 'http://iiif.io/api/image/1/context.json'.freeze

  def pages(work)
    work.pages.reorder(:position).pluck(:id, :title).map { |id, title| { id: id, title: title } }
  end

  def thumbnail_url(page)
    page.thumbnail_url
  rescue StandardError
    nil
  end

  # Large enough to read, without sending a full-resolution master per click
  def preview_url(page)
    canvas = page.sc_canvas
    if page.ia_leaf
      page.ia_leaf.facsimile_url
    elsif canvas && !page.image.attached? && page[:base_image].blank?
      service = canvas.sc_service_id.to_s.chomp('/')
      return canvas.sc_resource_id if service.blank?

      # Image API 1 calls the default quality "native" (as ScCanvas#thumbnail_url does)
      quality = canvas.sc_service_context == IIIF_IMAGE_API_1 ? 'native' : 'default'
      "#{service}/full/!#{PREVIEW_SIZE},#{PREVIEW_SIZE}/0/#{quality}.jpg"
    elsif page.image.attached?
      variant = page.image.variant(resize_to_limit: [PREVIEW_SIZE, PREVIEW_SIZE])
      helpers = Rails.application.routes.url_helpers
      ::ACTIVE_STORAGE_PROXY_LIST.include?(page.work.collection.owner.slug) ? helpers.rails_storage_proxy_url(variant) : helpers.url_for(variant)
    else
      page.image_url_for_download
    end
  rescue StandardError
    thumbnail_url(page)
  end

  def page_details(page)
    { id: page.id, title: page.title, image: preview_url(page), text: page.ai_plaintext.to_s }
  end
end
