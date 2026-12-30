# Starts, reviews and discards attempts to split a work into several works, from the work's AI settings (#6161)
class Work::SegmentationRunsController < WorkController
  before_action :authorized?
  before_action :require_segmentation_feature
  before_action :load_reviewable_run, only: %i[show update page_details page_thumbnail create_works]

  def create
    result = Segmentation::StartRun.new(work: @work, user: current_user, title_instructions: params[:title_instructions]).call

    if result.success?
      flash[:notice] = t('.success')
    else
      flash[:alert] = result.full_errors.message
    end
    redirect_to edit_collection_work_ai_transcriptions_path(@collection.owner, @collection, @work)
  end

  # The review screen
  def show
    @pages = Segmentation::Lib::ReviewPages.pages(@work)
    @items = @run.items.map(&:review_json)
  end

  # Remembers where the owner is in the review, unless the screen was drawn for an earlier run
  def update
    return head :conflict unless params[:run_id].to_i == @run.id

    position = params.require(:review_position).to_i.clamp(1, @work.pages.count)
    @run.update!(review_position: position)
    head :no_content
  end

  # The selected page's larger image and AI text
  def page_details
    page = @work.pages.find_by(id: params[:page_id])
    return head :not_found unless page

    render json: Segmentation::Lib::ReviewPages.page_details(page)
  end

  # A page's thumbnail, signed only when the review screen scrolls it into view
  def page_thumbnail
    page = @work.pages.find_by(id: params[:page_id])
    url = page && Segmentation::Lib::ReviewPages.thumbnail_url(page)
    return head :not_found if url.blank?

    redirect_to url, allow_other_host: true
  end

  # Accepts the reviewed split and queues the works to be created
  def create_works
    review_path = collection_work_segmentation_run_path(@collection.owner, @collection, @work)
    return redirect_to(review_path, alert: t('.stale')) unless params[:run_id].to_i == @run.id

    result = Segmentation::StartCreatingWorks.new(run: @run, user: current_user).call
    if result.success?
      redirect_to edit_collection_work_ai_transcriptions_path(@collection.owner, @collection, @work), notice: t('.success')
    else
      redirect_to review_path, alert: result.full_errors.message
    end
  end

  def destroy
    @work.segmentation_runs.unfinished.find_each(&:discard!)

    flash[:notice] = t('.success')
    redirect_to edit_collection_work_ai_transcriptions_path(@collection.owner, @collection, @work)
  end

  private

  def load_reviewable_run
    @run = @work.segmentation_runs.ready.last
    return if @run

    respond_to do |format|
      format.html do
        redirect_to edit_collection_work_ai_transcriptions_path(@collection.owner, @collection, @work), alert: t('work.segmentation_runs.not_ready')
      end
      format.json { render json: { error: t('work.segmentation_runs.not_ready') }, status: :conflict }
    end
  end
end
