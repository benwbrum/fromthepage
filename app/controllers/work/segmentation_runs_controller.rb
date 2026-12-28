# Starts and discards attempts to split a work into several works, from the work's AI settings (#6161)
class Work::SegmentationRunsController < WorkController
  before_action :authorized?
  before_action :require_segmentation_feature

  def create
    result = Segmentation::StartRun.new(work: @work, user: current_user, title_instructions: params[:title_instructions]).call

    if result.success?
      flash[:notice] = t('.success')
    else
      flash[:alert] = result.full_errors.message
    end
    redirect_to edit_collection_work_ai_transcriptions_path(@collection.owner, @collection, @work)
  end

  def destroy
    @work.segmentation_runs.unfinished.find_each(&:discard!)

    flash[:notice] = t('.success')
    redirect_to edit_collection_work_ai_transcriptions_path(@collection.owner, @collection, @work)
  end
end
