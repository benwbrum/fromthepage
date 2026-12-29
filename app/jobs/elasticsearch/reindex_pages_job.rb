# Refreshes the search entries of pages that moved to another work (Work::Lib::MovePages), apart from the move
# itself, so a search outage can't fail a split that has already happened, and retries on its own
class Elasticsearch::ReindexPagesJob < ApplicationJob
  queue_as :default

  def perform(user_id:, page_ids:)
    return unless ELASTIC_ENABLED

    PagesIndex.import(page_ids)
  end
end
