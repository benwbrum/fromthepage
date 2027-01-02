module ArticleHelper
  include AbstractXmlHelper

  def article_graph_map(article)
    return unless article.graph_attachment.attached? && article.map_attachment.attached?

    article.map_attachment.download.force_encoding(Encoding::UTF_8)
  rescue ActiveStorage::FileNotFoundError
    Rails.logger.warn("Missing relationship graph map for article #{article.id}")
    nil
  end
end
