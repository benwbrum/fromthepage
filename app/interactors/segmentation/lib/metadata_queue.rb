# The works a split created, as a queue for the owner to describe one after another (#6161). A work is done once
# its description is marked done (or sent for review); a work saved without that stays in the queue.
class Segmentation::Lib::MetadataQueue
  NOT_DONE_STATUSES = [*Work::DescriptionStatus::NEEDS_WORK, nil].freeze
  DONE_STATUSES = [Work::DescriptionStatus::NEEDS_REVIEW, Work::DescriptionStatus::DESCRIBED].freeze

  attr_reader :run

  def initialize(run)
    @run = run
  end

  # The run's queue, if the user may describe its works from @work's collection
  def self.for(run_id, user:, collection:)
    run = SegmentationRun.created.find_by(id: run_id)
    return unless run && user&.like_owner?(collection) && run.work&.collection_id == collection.id

    new(run)
  end

  # In page order. A work since moved to another collection has left the queue: whoever owns the split's
  # collection may not own that one.
  def works
    run.created_works.where(collection_id: run.work&.collection_id)
  end

  def not_done
    works.where(description_status: NOT_DONE_STATUSES)
  end

  def done
    works.where(description_status: DONE_STATUSES)
  end

  def include?(work)
    works.exists?(work.id)
  end

  # The next work still to describe after the given one, wrapping round to the start
  def next_after(work)
    not_done.where('works.id > ?', work.id).first || not_done.where.not(id: work.id).first
  end

  # The work's latest draft from the split's metadata runs, by work id
  def drafts(works)
    AiWorkMetadata.where(ai_work_metadata_run_id: run.ai_work_metadata_runs.select(:id), work_id: works.map(&:id))
                  .order(:id).index_by(&:work_id)
  end

  def page_counts(works)
    Page.where(work_id: works.map(&:id)).group(:work_id).count
  end

  def failed_drafts
    AiWorkMetadata.status_error.where(ai_work_metadata_run_id: run.ai_work_metadata_runs.select(:id))
  end
end
