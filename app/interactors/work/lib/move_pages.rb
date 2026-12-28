# Moves pages into another work, numbering them in the order given, and takes along the records that store a
# work_id beside their page_id (links to subjects, notes, table cells, deeds, API requests) and the sections the
# pages belong to (#6173). Work-level records with no page, such as the deed for adding the work, stay behind.
#
# Pages imported from the Internet Archive keep their leaves, and the target work gets its own copy of the
# source's IaWork, which their images are read through (page.work.ia_work.book_id).
#
# The source work is left with gaps in its page positions: callers renumber it (renumber) once they have moved
# everything, and update both works' statistics. Search entries for the moved pages are refreshed by reindex,
# which callers run after their transaction commits.
module Work::Lib::MovePages
  PAGE_RECORDS = [PageArticleLink, Note, TableCell, Deed, ExternalApiRequest].freeze

  def self.perform(pages:, to:)
    page_ids = pages.map(&:id)
    source = pages.first&.work

    pages.each_with_index do |page, index|
      page.update_columns(work_id: to.id, position: index + 1)
    end
    PAGE_RECORDS.each { |model| model.where(page_id: page_ids).update_all(work_id: to.id) }
    section_ids = Section.joins(:pages).where(pages: { id: page_ids }).distinct.pluck(:id)
    Section.where(id: section_ids).update_all(work_id: to.id)
    move_ia_leaves(source, page_ids, to)

    page_ids
  end

  def self.move_ia_leaves(source, page_ids, to)
    return unless source&.ia_work && IaLeaf.where(page_id: page_ids).exists?

    copy = to.ia_work || source.ia_work.dup.tap { |ia_work| ia_work.update!(work: to) }
    IaLeaf.where(page_id: page_ids).update_all(ia_work_id: copy.id)
  end

  # Numbers the work's pages 1, 2, 3… in their current order, writing only the positions that change
  def self.renumber(work)
    work.pages.reorder(:position, :id).pluck(:id, :position).each.with_index(1) do |(id, position), index|
      Page.where(id: id).update_all(position: index) unless position == index
    end
  end

  # Queued, so a search outage can't fail a move that has already been committed
  def self.reindex(page_ids, user: nil)
    return unless ELASTIC_ENABLED && page_ids.any?

    Elasticsearch::ReindexPagesJob.perform_later(user_id: user&.id, page_ids: page_ids)
  rescue StandardError => e
    Rails.logger.error("Could not queue search updates for moved pages #{page_ids.first}…: #{e.message}")
  end
end
