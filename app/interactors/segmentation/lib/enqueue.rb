# A split hands each step to the next job. perform_later can fail without raising (it returns false, or a job that
# wasn't enqueued), which would leave the run with no job to advance it, so callers raise instead.
module Segmentation::Lib::Enqueue
  module_function

  def check!(job, message)
    raise message unless job.is_a?(ActiveJob::Base) && job.successfully_enqueued?

    job
  end
end
