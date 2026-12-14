class RepairPageArticleLinkWorkIds < ActiveRecord::Migration[7.2]
  disable_ddl_transaction!

  class Link < ActiveRecord::Base
    self.table_name = 'page_article_links'
  end

  def up
    Link.in_batches(of: 10_000) do |links|
      links.joins('INNER JOIN pages ON pages.id = page_article_links.page_id')
           .where('NOT (page_article_links.work_id <=> pages.work_id)')
           .update_all('page_article_links.work_id = pages.work_id')
    end
  end

  def down
    # Keep the repaired work IDs on rollback.
  end
end
