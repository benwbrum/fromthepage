# Lets a CDN (Cloudflare) cache the HTML of a page for anonymous visitors.
#
# Rails decides what is cacheable; the CDN rule follows the origin
# Cache-Control header. Everything that isn't marked here keeps the Rails
# default `Cache-Control: max-age=0, private, must-revalidate`.
#
# Call `edge_cache_public` at the end of an action. After the action has
# rendered, the response is marked `public, s-maxage=<ttl>` only when the
# render is the same for every anonymous visitor:
#   - GET/HEAD request, 200 text/html response
#   - not an XHR request (those render without the layout)
#   - not an iOS browser (the image viewer gets a different source there, see
#     TranscribeHelper#single_osd_source)
#   - the request carries no cookies (no session, guest user, flash, consent
#     or layout preference can have changed the render) and nobody is signed in
#   - the collection or document set is visible to anonymous users
#   - the default locale was used (the CDN cache key doesn't include
#     Accept-Language)
#   - the page has no form with a per-session CSRF token
# These checks only decide what gets stored: a cache hit never reaches Rails, so
# the CDN rule must itself bypass requests with cookies, other languages and iOS
# browsers (see doc/client_side_performance.md).
#
# A cacheable response also gets a `Cache-Tag` header for targeted purges and
# sends no cookies, so a shared copy never carries anyone's session.
module EdgeCacheable
  extend ActiveSupport::Concern

  CACHE_TAG_HEADER = 'Cache-Tag'.freeze
  CSRF_FIELD = 'name="authenticity_token"'.freeze

  private

  # `collection` may be a Collection, a DocumentSet or nil. Both classes answer
  # `show_to?`; without one the response stays private.
  def edge_cache_public(collection: @collection, work: @work, page: @page)
    @edge_cache_request = {
      collection: collection,
      tags: edge_cache_tags(collection, work, page),
      locale: I18n.locale
    }
  end

  # Runs outside the action's callbacks, so after_action hooks that set
  # cookies (e.g. Ahoy) have already run.
  def process_action(*)
    super.tap { apply_edge_cache }
  end

  def apply_edge_cache
    return unless @edge_cache_request && edge_cacheable_response?

    expires_in 0, public: true, 's-maxage': Settings.edge_cache.ttl.to_i
    response.headers[CACHE_TAG_HEADER] = @edge_cache_request[:tags].join(',')

    # Send no Set-Cookie: the session store skips its write, and committing
    # the jar stops the cookie middleware from writing the cookies set while
    # rendering (consent defaults, analytics visit).
    request.session_options[:skip] = true
    request.cookie_jar.commit!
  end

  def edge_cacheable_response?
    return false unless request.get? || request.head?
    return false if request.xhr? || browser.platform.ios?
    return false unless response.status == 200 && response.media_type == 'text/html'
    return false unless request.cookies.empty?
    return false if user_signed_in? || current_user.present?
    return false unless @edge_cache_request[:locale].to_s == I18n.default_locale.to_s
    return false unless @edge_cache_request[:collection]&.show_to?(nil)
    return false if response.headers['Set-Cookie'].present?

    !response.body.include?(CSRF_FIELD)
  end

  # Collection and DocumentSet ids overlap, so each has its own prefix. Document
  # set pages also carry the parent's tag, so purging a collection covers them.
  def edge_cache_tags(collection, work, page)
    tags = []
    if collection.is_a?(DocumentSet)
      tags << "d-#{collection.id}"
      tags << "c-#{collection.collection_id}"
    elsif collection
      tags << "c-#{collection.id}"
    end
    tags << "w-#{work.id}" if work
    tags << "p-#{page.id}" if page
    tags
  end
end
