# Autosaves the owner's changes on the split review screen (#6161): split at a page, merge a work into the one
# before it, or change its title. Each answers with the item as the screen draws it.
class Work::SegmentationItemsController < WorkController
  before_action :authorized?
  before_action :require_segmentation_feature
  before_action :load_run
  before_action :load_item, only: %i[update destroy]

  def create
    page = @work.pages.find_by(id: params[:page_id])
    respond Segmentation::Split.new(run: @run, user: current_user, page: page, title: params[:title]).call
  end

  # A blank title is allowed: it leaves the work for the owner to title before the works are created
  def update
    raise ActionController::ParameterMissing, :title unless params.key?(:title)

    respond Segmentation::Retitle.new(run: @run, user: current_user, item: @item, title: params[:title].to_s).call
  end

  def destroy
    respond Segmentation::Merge.new(run: @run, user: current_user, item: @item).call
  end

  private

  # The run the screen was drawn for. A change made in an old tab, after that run was discarded and a new one
  # finished, is refused rather than applied to the new run.
  def load_run
    @run = @work.segmentation_runs.find_by(id: params[:run_id])
    render json: { error: t('work.segmentation_runs.not_ready') }, status: :conflict unless @run&.ready?
  end

  def load_item
    @item = @run.segmentation_items.find_by(id: params[:id])
    render json: { error: t('work.segmentation_runs.not_ready') }, status: :not_found unless @item
  end

  def respond(result)
    if result.success?
      render json: { item: result.item.destroyed? || result.item.removed? ? nil : result.item.review_json }
    else
      render json: { error: result.full_errors.message }, status: :unprocessable_entity
    end
  end
end
