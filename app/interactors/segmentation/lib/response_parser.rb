# Parses Gemini's answer for one window: {"items": [{"first_page": 12, "title": "..."}, ...]}.
# Raises InvalidResponse when the answer can't be used, so the window is asked again.
module Segmentation::Lib::ResponseParser
  class InvalidResponse < StandardError; end

  module_function

  # Items whose first page is in range (the pages the window saw), in page order, one per page
  def parse(text, range)
    json = JSON.parse(text.to_s[/\{.*\}/m] || '')
    items = json.is_a?(Hash) ? json['items'] : nil
    raise InvalidResponse, 'answer has no items list' unless items.is_a?(Array)

    items.filter_map do |item|
      raise InvalidResponse, 'item is not an object' unless item.is_a?(Hash)

      page = Integer(item['first_page'], exception: false)
      raise InvalidResponse, "first_page #{item['first_page'].inspect} is not a page number" if page.nil?
      next unless range.cover?(page)

      { first_page: page, title: item['title'].to_s.squish.truncate(SegmentationItem::TITLE_LIMIT).presence }
    end.uniq { |item| item[:first_page] }.sort_by { |item| item[:first_page] }
  rescue JSON::ParserError => e
    raise InvalidResponse, "answer is not JSON (#{e.message.truncate(100)})"
  end
end
