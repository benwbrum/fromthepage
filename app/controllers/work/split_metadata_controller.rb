# The queue for describing the works a split created, and drafting their metadata with AI (#6161)
class Work::SplitMetadataController < WorkController
  PER_PAGE = 50
  FILTERS = %w[not_done done all].freeze

  before_action :authorized?
  before_action :require_segmentation_feature
  before_action :load_queue
  before_action :require_ai_work_metadata_feature, only: %i[create retry]

  def show
    @filter = params[:filter].presence_in(FILTERS) || FILTERS.first
    scope = { 'not_done' => @queue.not_done, 'done' => @queue.done }.fetch(@filter, @queue.works)
    @works = scope.paginate(page: params[:page], per_page: PER_PAGE)
    @drafts = @queue.drafts(@works)
    @page_counts = @queue.page_counts(@works)
    @metadata_run = @queue.run.metadata_run
  end

  # Drafts metadata for every work the split created
  def create
    result = AiWorkMetadata::StartRun.new(collection: @work.collection, user: current_user, kind: :split,
                                          segmentation_run: @queue.run).call
    respond(result, t('.success'))
  end

  def retry
    result = AiWorkMetadata::RetryFailed.new(collection: @work.collection, user: current_user, drafts: @queue.failed_drafts).call
    respond(result, t('.success'))
  end

  # Gives a work the title its AI draft suggested
  def use_suggested_title
    work = @queue.works.find_by(id: params[:target_work_id])
    title = work && @queue.drafts([work])[work.id]&.suggested_title
    if title && work.update(title: title)
      redirect_to queue_path, notice: t('.success', title: title)
    else
      redirect_to queue_path, alert: t('.failed')
    end
  end

  private

  def load_queue
    # The work's own collection: @collection is a document set when the URL went through one
    @queue = Segmentation::Lib::MetadataQueue.for(params[:run_id], user: current_user, collection: @work.collection)
    return if @queue && @queue.run.work_id == @work.id

    redirect_to edit_collection_work_ai_transcriptions_path(@collection.owner, @collection, @work), alert: t('work.split_metadata.not_found')
  end

  # As in the other AI metadata controllers
  def require_ai_work_metadata_feature
    head :not_found unless helpers.ai_work_metadata_available?(@work.collection)
  end

  def respond(result, notice)
    if result.success?
      redirect_to queue_path, notice: notice
    else
      redirect_to queue_path, alert: result.full_errors.message
    end
  end

  def queue_path
    split_metadata_collection_work_path(@work.collection.owner, @work.collection, @work, run_id: @queue.run.id, filter: params[:filter].presence)
  end
end
