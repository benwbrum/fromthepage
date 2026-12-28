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

  def update
    respond Segmentation::Retitle.new(run: @run, user: current_user, item: @item, title: params.require(:title)).call
  end

  def destroy
    respond Segmentation::Merge.new(run: @run, user: current_user, item: @item).call
  end

  private

  # The run under review: a work has at most one ready run (Segmentation::StartRun)
  def load_run
    @run = @work.segmentation_runs.ready.last
    render json: { error: t('work.segmentation_runs.not_ready') }, status: :conflict unless @run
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
