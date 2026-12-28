# Creates the works a reviewed split proposes (#6161), all or none, in one transaction. The original work keeps
# the first item's pages and takes its title; every later item becomes a new work in the same collection, with
# the original's settings, scribes, document sets and original_metadata, and its pages moved across with their
# records (Work::Lib::MovePages).
#
# Pages are grouped by their current position, so pages added since the analysis join the item before them, and
# pages before the first item join the first. An item whose first page was deleted was deleted with it.
#
# Each page records its position in the work (PageOrigin), and the run keeps a snapshot of that work, so exports
# can trace pages back to it. Pages of a work split before keep their first origin; a work split again records no
# new ones, since its positions are not positions in the uploaded work.
#
# @params run: required - a SegmentationRun that is creating (Segmentation::StartCreatingWorks)
class Segmentation::CreateWorks < ApplicationInteractor
  COPIED_ATTRIBUTES = %w[
    collection_id owner_user_id supports_translation restrict_scribes scribes_can_edit_titles pages_are_meaningful
    ocr_correction in_scope transcription_conventions translation_instructions original_metadata
  ].freeze

  attr_accessor :works

  def initialize(run:)
    @run = run

    super
  end

  def perform
    @works = []
    @moved_page_ids = []

    ActiveRecord::Base.transaction do
      @run.lock!
      raise ArgumentError, 'These works are not waiting to be created' unless @run.creating?

      @work = @run.work
      raise ArgumentError, 'The work for this split no longer exists' unless @work

      @work.lock!
      create_works
      @run.update!(status: :created, works_created_at: Time.current)
    end

    Work::Lib::MovePages.reindex(@moved_page_ids, user: @run.user)
  end

  private

  def create_works
    pages = @work.pages.reorder(:position, :id).to_a
    groups = group_pages(pages, @run.items.to_a)
    snapshot_source(pages.size)
    record_origins(pages)

    groups.each_with_index do |(item, group), index|
      work = index.zero? ? keep_original(item) : create_work(item, group)
      item.update_columns(work_id: work.id)
      @works << work
    end

    finish_original
  end

  # [[item, pages], …] in page order
  def group_pages(pages, items)
    raise ArgumentError, 'This split has no works to create' if items.empty?

    starts = items.index_by(&:page_id)
    pages.each_with_object([]) do |page, groups|
      item = starts[page.id]
      if groups.empty?
        groups << [items.first, [page]]
      elsif item && item != items.first
        groups << [item, [page]]
      else
        groups.last[1] << page
      end
    end
  end

  def snapshot_source(page_count)
    @run.update!(
      source_work_id: @work.id,
      source_title: @work.title,
      source_identifier: @work.identifier,
      source_uploaded_filename: @work.uploaded_filename,
      source_page_count: page_count
    )
  end

  def record_origins(pages)
    return if PageOrigin.exists?(page_id: pages.map(&:id))

    now = Time.current
    PageOrigin.insert_all!(pages.each_with_index.map do |page, index|
      { page_id: page.id, segmentation_run_id: @run.id, original_position: index + 1, created_at: now, updated_at: now }
    end)
  end

  def keep_original(item)
    @work.update!(title: item.title)
    @work
  end

  def create_work(item, pages)
    work = Work.new(@work.attributes.slice(*COPIED_ATTRIBUTES))
    work.assign_attributes(title: item.title, split_from_work_id: @work.id)
    work.scribe_ids = @work.scribe_ids
    work.document_set_ids = @work.document_set_ids
    work.save!

    @moved_page_ids.concat(Work::Lib::MovePages.perform(pages: pages, to: work))
    work.pages.reset
    work.update_statistic
    work.set_next_untranscribed_page
    work
  end

  def finish_original
    Work::Lib::MovePages.renumber(@work)
    @work.pages.reset
    @work.update_columns(featured_page: nil) if @work.featured_page && !@work.pages.exists?(id: @work.featured_page)
    @work.update_statistic
    @work.update_next_untranscribed_pages
  end
end
