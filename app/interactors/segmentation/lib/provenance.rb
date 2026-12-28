# Where split works came from (#6161), for the Page Details and Work Metadata CSV exports. Each split page knows its
# position in the original (PageOrigin), and the original is named from the snapshot on the split that first moved
# it (SegmentationRun#source_*), so the values survive reordering pages and renaming or deleting the original.
module Segmentation::Lib::Provenance
  HEADERS = ['Original Work Title', 'Original Work ID', 'Original Pages'].freeze
  PAGE_POSITION_HEADER = 'Original Page Position'.freeze

  # { work_id => [original title, original id, "34–41"] } for the works with split pages; one query, so exports
  # without split works get no extra columns and pay for nothing more
  def self.work_values(works)
    rows = PageOrigin.joins(:page).where(pages: { work_id: works.pluck(:id) })
                     .group('pages.work_id', :segmentation_run_id)
                     .pluck('pages.work_id', :segmentation_run_id, Arel.sql('MIN(original_position)'), Arel.sql('MAX(original_position)'))
    runs = SegmentationRun.where(id: rows.map(&:second)).index_by(&:id)

    rows.sort_by { |row| row[2] }.each_with_object({}) do |(work_id, run_id, first, last), values|
      run = runs[run_id]
      values[work_id] ||= [run.source_title, run.source_work_id, first == last ? first.to_s : "#{first}–#{last}"]
    end
  end

  def self.blank
    Array.new(HEADERS.size)
  end
end
