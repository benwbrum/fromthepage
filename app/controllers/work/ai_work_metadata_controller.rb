class Work::AiWorkMetadataController < WorkController
  before_action :authorized?
  before_action :require_ai_work_metadata_feature, only: :create

  def show
    @ai_work_metadata = @work.ai_work_metadata.find(params[:id])
  end

  def create
    @result = AiWorkMetadata::Create.new(work: @work, user: current_user).call

    respond_to(&:turbo_stream)
  end

  private

  def require_ai_work_metadata_feature
    head :not_found unless helpers.ai_work_metadata_available?(@collection)
  end
end
