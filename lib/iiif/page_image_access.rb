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
      after_action :prevent_caching_private_page_image, only: [:show, :info]
    end

    private

    def authorize_page_image
      # Same ids as FromThePageFileResolver#find. Riiif's render cache is read before the resolver,
      # so a deleted page's image could still come from it: a missing page is a 404 here.
      page = Page.find_by(id: params[:id]) if /\A\d+\z/.match?(params[:id].to_s)
      return deny_page_image(:not_found) if page.nil?
      return if page_image_visible?(page)

      deny_page_image(page_image_users.any? ? :forbidden : :unauthorized)
    end

    def deny_page_image(status)
      response.headers['Access-Control-Allow-Origin'] = '*'
      response.headers['Cache-Control'] = 'no-store'
      head(status)
    end

    # Riiif lets browsers keep an image for a year. One that needed a permission check must be
    # checked again next time, after a logout or once access is taken away.
    def prevent_caching_private_page_image
      return unless @page_image_checked_access

      # Riiif's expires_in went into response.cache_control, which Rails turns into the header later
      response.cache_control.replace(no_store: true)
    end

    def page_image_visible?(page)
      return true if page.is_public?

      collection = page.work.collection
      return true if collection.api_access

      @page_image_checked_access = true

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
