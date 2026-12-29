module ApplicationHelper
  def shared_page_header(&block)
    # Turbo Stream updates render the tabs directly into their existing target.
    if request.format.symbol == :html
      content_for(:page_header, &block)
    else
      capture(&block)
    end
  end

  def contact_form_token
    ("#{Time.now.year}#{Time.now.month}#{Time.now.day}".to_i * 32 / 7)
  end


  # dead code
  def billing_host
    if defined? BILLING_HOST
      BILLING_HOST
    else
      if params[:debug_billing]
        session[:debug_billing]=true
      end
      if session[:debug_billing]
        if defined? BILLING_HOST_DEVELOPMENT
          BILLING_HOST_DEVELOPMENT
        else
          nil
        end
      else
        nil
      end
    end
  end

  def html_block(tag)
    render({ partial: 'page_block/html_block',
             locals:               { tag: tag,
                page_block: @html_blocks[tag],
                origin_controller: controller_name,
                origin_action: action_name
              }
          })
  end

  def file_to_url(filename)
    if filename
      # Strip the path before 'public'
      web_path = filename.sub(/.*public/, '')
      # Split the path into directory and filename components, URL encode each part
      # to handle special characters like # in filenames
      path_parts = web_path.split('/')
      encoded_parts = path_parts.map { |part| ERB::Util.url_encode(part) }
      encoded_parts.join('/')
    else
      ''
    end
  end

  def profile_picture(user, gravatar_size = nil)
    render({
              partial: 'shared/profile_picture',
              locals: { user: user, gravatar_size: gravatar_size }
      })
  end

  def svg_symbol(id, options = {})
    content_tag(:svg, options) do
      content_tag(:use, nil, 'xlink:href': asset_path('symbols.svg') + id)
    end
  end

  # ripped off from
  # http://wiki.rubyonrails.org/rails/pages/CategoryTreeUsingActsAsTree
  def display_categories(categories, parent_id, expanded = false, &block)
    ret = "<ul>\n"
      for category in categories
        if category.parent_id == parent_id
          ret << "<li#{' class="expanded"' if expanded}>"
          ret << yield(category)
          ret << display_categories(category.children, category.id, expanded, &block) if category.children.any?
          ret << '</li>'
        end
      end
    ret << "</ul>\n"
  end

  def deeds_for(options = {})
    limit = options[:limit] || 20

    condition = [String.new]

    if options[:types]
      condition[0] << 'deed_type IN (?)'
      condition << options[:types]
    end

    if options[:user_id]
      condition[0] << ' AND ' unless condition[0].length == 0
      condition[0] << 'user_id = ?'
      condition << options[:user_id]
    end

    if options[:not_user_id]
      condition[0] << ' AND ' unless condition[0].length == 0
      condition[0] << 'user_id != ?'
      condition << options[:not_user_id]
    end

    suppress_collection = false
    if options[:collection]
      # Avoid scanning the global timeline. Sparse filters also need the
      # type indexes, e.g. when the collection has only work additions.
      indexes = %w[
        index_deeds_on_collection_id_and_created_at
        index_deeds_on_work_id_and_created_at
      ]
      if options[:types]
        indexes << 'index_deeds_on_collection_id_and_deed_type_and_created_at'
        indexes << 'index_deeds_on_work_id_and_deed_type_and_user_id_and_created_at'
      end

      deeds = @collection.deeds.active
                         .from("deeds FORCE INDEX (#{indexes.join(', ')})")
                         .where(condition)
                         .reorder(created_at: :desc)
                         .limit(limit)
      suppress_collection = true
    else
      # restricting to visible collections first speeds up the query
      limited = Deed.where(is_public: true)
      if options[:owner]
        owner = User.friendly.find(options[:owner].id)
        deeds = limited.where(collection_id: owner.all_owner_collections.ids).order('deeds.created_at DESC').limit(limit)
      elsif options[:user_id]
        deeds = Deed.where(condition).order('deeds.created_at DESC').limit(limit)
      else
        deeds = limited.where(condition).order('deeds.created_at DESC').limit(limit)
      end
    end
    options[:suppress_collection] = suppress_collection
    render partial: 'deed/deeds', locals: { limit: limit, deeds: deeds, options: options }
  end

  def show_prerender(prerender, locale)
    begin
      prerenders = JSON.parse(prerender)
      unless rendered = prerenders[locale.to_s] # show prerender in specified locale
        # prerender doesn't have specified locale, show first fallback that prerender has
        fallback = (I18n.fallbacks[locale].map(&:to_s) & prerenders.keys).first
        rendered = prerenders[fallback]
      end
      rendered
    rescue JSON::ParserError => e
      # prerender is a string, not hash
      prerender
    end
  end

  def validation_summary(errors)
    if errors.is_a?(Enumerable) && errors.any?
      render({ partial: 'shared/validation_summary', locals: { errors: errors } })
    end
  end

  def page_title(title = nil)
    base_title = 'FromThePage'

    if title.blank?
      base_title
    else
      current_page?('/') ? title : "#{title.squish} | #{base_title}"
    end
  end

  def work_title
    if @document_set
      "#{@work.title} (#{@document_set.title})"
    elsif @collection
      "#{@work.title} (#{@collection.title})"
    else
      @work.title
    end
  end

  def language_attrs(collection)
    direction = Rtl.rtl?(collection.text_language) ? 'rtl' : 'ltr'

    language = ISO_639.find_by_code(collection.text_language)
    language = ISO_639.find_by_code('en') if language.nil?

    display_language = language.alpha2

    attrs = {
      'lang'=>"#{display_language}",
      'dir'=>"#{direction}",
      'class'=>"#{direction}"
    }
    attrs
  end

  def fromthepage_version
    Fromthepage::Application::Version
  end

  def value_to_html(value)
    if value.is_a? String
      safe_text(value)
    elsif value.is_a? Array
      if value.first.is_a? String
        value.map { |v| safe_text(v) }.join('; ')
      else
        value.map { |e| safe_text(e['@value']) }.join('; ')
      end
    elsif value.is_a? Hash
      if value.keys.include?('@language') && value.keys.include?('@value')
        safe_text(value['@value'])
      else
        value.values.map { |value_array| safe_text(value_array.first) }.join('<br/>')
      end
    end
  end

  def safe_text(text)
    doc = Nokogiri::HTML::DocumentFragment.parse(
      text.to_s.tr('“”', '"')
    )

    doc.css('script').remove

    doc.to_html.html_safe
  end

  def html_metadata_from_work(work)
    return '' unless work.original_metadata.present?

    html_metadata(JSON.parse(work.original_metadata))
  end

  def html_metadata(metadata_hash)
    html = ''
    metadata_hash.each do |md|
      label = md['label']
      if label.is_a? Array
        label = label.first['@value']
      elsif label.is_a? Hash
        label = label.values.map { |label_array| label_array.first }.join(' / ')
      end
      value = md['value']

      html += "<p><b>#{label}</b>: #{value_to_html(value)} </p>\n\n"
    end
    html
  end

  def target_collection_options(default)
    option_data = {}
    current_user.collections.sort { |a, b| a.title <=> b.title }.each do |c|
      option_data[c.title]=c.id
      c.document_sets.sort { |a, b| a.title <=> b.title }.each do |set|
        option_data[" -- #{set.title}"] = "D#{set.id}"
      end
    end

    if @collection
      if @collection.is_a? Collection
        options_for_select(option_data, @collection.id)
      else
        options_for_select(option_data, "D#{@collection.id}")
      end
    else
      options_for_select(option_data)
    end
  end

  def feature_enabled?(feature)
    session[:features] && session[:features][feature.to_s]
  end

  def ai_work_metadata_available?(collection)
    feature_enabled?(:ai_work_metadata) || collection.ai_work_metadata_enabled?
  end

  def ai_work_metadata_form_available?(collection)
    feature_enabled?(:ai_work_metadata) && collection.metadata_entry? && collection.metadata_fields.exists?
  end

  # makes an intro block into a snippet by removing style tag, stripping tags, and truncating
  def to_snippet(intro_block)
    return '' if intro_block.blank?

    begin
      # remove style tag, Loofah.fragment.text doesn't do this (strip_tags does)
      doc = Nokogiri::HTML(intro_block)
      doc.xpath('//style').each { |n| n.remove }
      # strip tags and truncate
      text = Loofah.fragment(doc.to_s).text(encode_special_chars: false)
      truncate(text.to_s, length: 300, separator: ' ') || ''
    rescue => e
      # If anything goes wrong, return empty string
      ''
    end
  end

  def timeago(time, options = {})
    options[:class] ||= 'timeago'
    content_tag(:time, time.to_s, options.merge(datetime: time.getutc.iso8601)) if time
  end

  def mobile_device?
    !!(request.user_agent =~ /Mobile/)
  end

  def pagination_options_collection
    [
      ['50', 50],
      ['200', 200],
      [I18n.t('will_paginate.all'), -1]
    ]
  end

  def default_split_title(work)
    first_page = work.pages.order(:position).first
    if first_page&.title.present? &&
       first_page.title !~ /\A(Untitled Page )?\d+\z/ &&
       first_page.title != work.title
      return first_page.title
    end
    base = work.title
    existing_count = work.collection.works.where('title LIKE ?', "#{ActiveRecord::Base.sanitize_sql_like(base)} %").count
    "#{base} #{existing_count + 1}"
  end
end
