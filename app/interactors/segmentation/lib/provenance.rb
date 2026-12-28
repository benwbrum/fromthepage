# Where a split work came from (#6161), for the Page Details and Work Metadata CSV exports. Values come from the
# snapshot on the work's first split (Work#provenance_run), so they survive renaming or deleting the original.
# Original pages and page positions are left blank once pages have been added to or deleted from the work.
module Segmentation::Lib::Provenance
  HEADERS = ['Original Work Title', 'Original Work ID', 'Original Pages'].freeze
  PAGE_POSITION_HEADER = 'Original Page Position'.freeze

  # Only exports that include a split work get the extra columns
  def self.any?(works)
    works.pluck(:segmentation_run_id).any?
  end

  # [title, id, "34–41"] for the work, blank if it wasn't split
  def self.work_values(work, positions)
    run = work.provenance_run
    return Array.new(HEADERS.size) unless run

    [run.source_title, run.source_work_id, positions && "#{positions.first}–#{positions.last}"]
  end

  # The page positions the work's pages had in the original, or nil
  def self.positions(work, page_count = nil)
    return unless work.segmentation_run_id

    work.split_original_positions(page_count || work.pages.count)
  end
end
