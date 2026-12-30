# Shared by the review actions (Segmentation::Split, Merge and Retitle, #6161): only the work's
# owner may change a run's suggestions, and only while they are ready for review. Each change happens under the
# run's row lock, so it can't race a discard or another change.
module Segmentation::Lib::Review
  private

  def with_reviewable_run(run, user)
    raise ArgumentError, 'Only the owner can review this split' unless run.work && user&.like_owner?(run.work)

    run.with_lock do
      raise ArgumentError, 'These suggestions are no longer open for review' unless run.ready?

      yield
    end
  end

  # The work's first page always starts the first item
  def first_page?(run, page)
    run.work.pages.reorder(:position).pick(:id) == page.id
  end
end
