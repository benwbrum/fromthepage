class AiWorkMetadata::Create < ApplicationInteractor
  include AiWorkMetadata::Lib::Common

  class AlreadyRunning < StandardError; end
  class NoFields < StandardError; end

  attr_reader :ai_work_metadata

  # Starts one work-level attempt using the currently saved project settings.
  # @params work: required Work
  # @params user: required collection owner or admin
  # @params model: optional Gemini model
  def initialize(work:, user:, model: nil)
    @work = work
    @collection = work.collection
    @user = user
    @model = model

    super
  end

  def perform
    check_user_permission
    model = sanitize_model

    @collection.with_lock do
      if @work.ai_work_metadata.active.exists?
        raise AlreadyRunning, 'AI metadata generation is already in progress'
      end

      configuration = AiWorkMetadata::Lib::Configuration.capture(@collection)
      raise NoFields, 'Collection has no metadata fields configured' if configuration.fetch('fields').empty?

      @ai_work_metadata = @work.ai_work_metadata.create!(
        model: model,
        status: :new,
        prompt: AiWorkMetadata::Lib::PromptBuilder.new(work: @work, configuration: configuration).build,
        generation_configuration: configuration
      )

      unless AiWorkMetadata::GenerateJob.perform_later(user_id: @user.id, ai_work_metadata_id: @ai_work_metadata.id)
        raise ActiveJob::EnqueueError, 'AI metadata generation could not be queued'
      end
    end
  end
end
