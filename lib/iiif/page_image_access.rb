module Riiif
  # Who can load a page's image from /image-service: anyone who can open the page, plus the
  # API clients that can read its IIIF manifest (see ApplicationController#check_api_access).
  #
  # This is a before_action instead of a Riiif authorization_service because Riiif renders its
  # "unauthorized" image through the same cache key as the real one. A denied request could
  # get the real image, or leave the error image in the cache for everyone else.
  module PageImageAccess
    extend ActiveSupport::Concern

    included do
      before_action :authorize_page_image, only: [:show, :info]
    end

    private

    def authorize_page_image
      # Same id as FromThePageFileResolver#find, which handles pages that don't exist
      page = Page.find_by(id: params[:id].to_i)
      return if page.nil? || page_image_visible?(page)

      response.headers['Access-Control-Allow-Origin'] = '*'
      response.headers['Cache-Control'] = 'no-store'
      head(page_image_users.any? ? :forbidden : :unauthorized)
    end

    def page_image_visible?(page)
      return true if page.is_public?

      collection = page.work.collection
      return true if collection.api_access

      page_image_users.any? do |user|
        user.admin || user.like_owner?(collection) || user.collaborator?(collection) ||
          page.work.document_sets.any? { |document_set| user.collaborator?(document_set) }
      end
    end

    def page_image_users
      @page_image_users ||= [current_user, page_image_api_user].compact
    end

    def page_image_api_user
      authenticate_with_http_token { |token, _options| User.find_by(api_key: token) if token.present? }
    end
  end
end
