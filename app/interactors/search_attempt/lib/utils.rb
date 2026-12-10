class SearchAttempt::Lib::Utils
  # Wraps each search term in transcription HTML with a highlight span. The text is changed as
  # Nokogiri nodes, never parsed again as markup, so escaped text like "&lt;img&gt;" stays text.
  def self.highlight_terms(transcription, search_string)
    doc = Nokogiri::HTML.fragment(transcription)
    terms = search_string.to_s.split.map { |term| Regexp.escape(term) }
    return doc.to_html.html_safe if terms.empty?

    words_regex = /\b(#{terms.join('|')})\b/i

    text_nodes = []
    doc.traverse { |node| text_nodes << node if node.text? && node.parent.name != 'script' }

    text_nodes.each do |node|
      # With one capture group, split puts the matches at the odd indexes
      parts = node.content.split(words_regex)
      next if parts.length < 2

      parts.each_with_index do |part, index|
        next if part.empty?

        if index.odd?
          highlight = doc.document.create_element('span', class: 'highlighted')
          highlight.content = part
          node.add_previous_sibling(highlight)
        else
          node.add_previous_sibling(doc.document.create_text_node(part))
        end
      end
      node.remove
    end

    doc.to_html.html_safe
  end

  def self.generate_link(search_attempt)
    url_helpers = Rails.application.routes.url_helpers
    case search_attempt.search_type
    when 'work'
      url_helpers.paged_search_path(search_attempt, format: :html)
    when 'collection'
      url_helpers.paged_search_path(search_attempt, format: :html)
    when 'collection-title'
      collection = search_attempt.collection || search_attempt.document_set
      url_helpers.collection_path(collection.owner, collection, search_attempt_id: search_attempt.id, format: :html)
    when 'findaproject'
      url_helpers.search_attempt_path(search_attempt, format: :html)
    end
  end

  def self.query_results(search_attempt)
    query = sanitize_and_format_search_string(search_attempt.query)

    case search_attempt.search_type
    when 'work'
      if search_attempt.work_id.present? && query.present?
        query = precise_search_string(query)
        results = Page.order('work_id, position')
                      .joins(:work)
                      .where(work_id: search_attempt.work_id)
                      .where('MATCH(search_text) AGAINST(? IN BOOLEAN MODE)', query)
      else
        results = Page.none
      end
    when 'collection'
      collection = search_attempt.collection || search_attempt.document_set

      if collection.present? && query.present?
        query = precise_search_string(query)
        results = Page.order('work_id, position')
                      .joins(:work)
                      .where(work_id: collection.works.select(:id))
                      .where('MATCH(search_text) AGAINST(? IN BOOLEAN MODE)', query)
      else
        results = Page.none
      end
    when 'collection-title'
      collection = search_attempt.collection || search_attempt.document_set
      results = collection.search_works(query).includes(:work_statistic)
    else
      # when 'findaproject'
      results = Collection.search(query).unrestricted + DocumentSet.search(query).unrestricted
    end

    search_attempt.update_attribute(:hits, results.count)

    results
  end

  def self.sanitize_and_format_search_string(search_string)
    return '' unless search_string.present?

    CGI.escapeHTML(search_string)
  end

  def self.precise_search_string(search_string)
    return search_string if search_string.match(/["+-]/)

    search_string.gsub!(/\s+/, ' ')
    "+\"#{search_string}\""
  end
end
