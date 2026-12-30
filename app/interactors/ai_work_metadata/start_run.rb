# Launches AI metadata drafting from the collection AI settings tab.
#
# - sample:    drafts the collection's sample set (SubjectHeadings::CreateSampleSet) for the owner to review
# - remainder: drafts every work outside the sample, with the reviewed sample works as prompt examples
# - all:       drafts every work without examples (the owner skipped the sample)
# - split:     drafts the works a split created (segmentation_run), from the split's queue page (#6161)
#
# Drafts are written from AI transcriptions, so pages without one are AI-transcribed first. The run
# waits (AiWorkMetadata::StartRunJob) until the collection's transcription has finished, then chooses
# its works and queues the drafts (AiWorkMetadata::StartRun.begin!). A split run doesn't wait: its pages
# were AI-transcribed before the split was analyzed.
class AiWorkMetadata::StartRun < ApplicationInteractor
  include AiWorkMetadata::Lib::Common

  attr_accessor :run

  def initialize(collection:, user:, kind:, segmentation_run: nil)
    @collection = collection
    @user = user
    @kind = kind.to_s
    @segmentation_run = segmentation_run

    super
  end

  def perform
    check_user_permission
    raise ArgumentError, "Unknown AI metadata run: #{@kind}" unless AiWorkMetadataRun::KINDS.include?(@kind)
    raise ArgumentError, 'Collection has no metadata fields configured' unless @collection.metadata_fields.exists?
    raise ArgumentError, 'There are no works to draft' unless @collection.works.exists?
    raise ArgumentError, 'AI metadata drafting is already waiting for AI transcription' if @collection.ai_work_metadata_runs.where(started_at: nil).exists?

    return start_split if @kind == 'split'

    example_ids = @kind == 'remainder' ? self.class.reviewed_sample_work_ids(@collection) : []
    @run = @collection.ai_work_metadata_runs.create!(kind: @kind, user: @user, example_work_ids: example_ids)

    if AiWorkMetadata::Lib::CollectionTranscription.complete?(@collection)
      self.class.begin!(@run)
    else
      AiWorkMetadata::Lib::CollectionTranscription.launch!(@collection, @user)
      AiWorkMetadata::StartRunJob.perform_later(user_id: @user.id, run_id: @run.id)
    end
  end

  # Drafts the split's works once, at once. The split's row lock makes a second request wait and then find the
  # first one's run.
  def start_split
    raise ArgumentError, 'These works were not created by a split' unless @segmentation_run

    @segmentation_run.with_lock do
      check_split
      @run = @collection.ai_work_metadata_runs.create!(kind: @kind, user: @user, segmentation_run: @segmentation_run)
      self.class.begin!(@run)
    end
  end

  def check_split
    raise ArgumentError, 'These works were not created by a split' unless @segmentation_run.created?
    raise ArgumentError, 'These works are not in this collection' unless @segmentation_run.work&.collection_id == @collection.id
    raise ArgumentError, 'AI metadata has already been drafted for these works' if @segmentation_run.ai_work_metadata_runs.exists?
    # BulkCreate would skip a work with a draft under way, leaving it out of the split's run
    if AiWorkMetadata.active.where(work_id: Segmentation::Lib::MetadataQueue.new(@segmentation_run).works.select(:id)).exists?
      raise ArgumentError, 'Some of these works are already being drafted. Try again once those drafts finish.'
    end
  end

  # Chooses the run's works and queues their drafts. Called once the collection is transcribed.
  # If that fails, the run is deleted and the error raised again.
  def self.begin!(run)
    run.with_lock do
      return false unless run.waiting?

      collection = run.collection
      work_ids = work_ids_for(run)
      if work_ids.any?
        drafts = AiWorkMetadata::BulkCreate.new(collection: collection, user: run.user, scope: { work_ids: work_ids },
                                                model: run.sample? ? AiWorkMetadata::SUBJECT_HEADING_MODEL : nil, run: run).call
        raise drafts.full_errors unless drafts.success?

        AiWorkMetadata::BulkGenerateJob.perform_later(user_id: run.user.id, collection_id: collection.id,
                                                      scope: { work_ids: work_ids })
      end
      run.update!(started_at: Time.current)
    end
    true
  rescue StandardError
    # A run that can't start would otherwise wait forever and block new runs for the collection. The
    # locking read waits out any other begin! and rechecks, so a run started meanwhile is kept.
    AiWorkMetadataRun.transaction do
      AiWorkMetadataRun.lock.find_by(id: run.id, started_at: nil)&.destroy!
    end
    raise
  end

  # The collection's sample set, or nil
  def self.sample_set(collection)
    collection.document_sets.find_by(title: SubjectHeadings::CreateSampleSet::TITLE)
  end

  # Works outside the sample that no remainder or skip-the-sample run has drafted yet,
  # including works added after earlier runs
  def self.remaining_work_ids(collection)
    bulk_runs = collection.ai_work_metadata_runs.where(kind: %w[remainder all split])
    drafted = AiWorkMetadata.where(ai_work_metadata_run_id: bulk_runs.select(:id)).select(:work_id)
    collection.works.where.not(id: sample_set(collection)&.work_ids || []).where.not(id: drafted).pluck(:id)
  end

  # Sample works whose AI draft the owner has reviewed
  def self.reviewed_sample_work_ids(collection)
    set = sample_set(collection)
    return [] unless set

    AiWorkMetadata.where(work_id: set.work_ids).where.not(reviewed_at: nil).distinct.pluck(:work_id)
  end

  def self.work_ids_for(run)
    collection = run.collection
    case run.kind
    when 'sample' then sample_work_ids(collection, run.user)
    when 'remainder' then remaining_work_ids(collection)
    when 'split' then run.segmentation_run ? Segmentation::Lib::MetadataQueue.new(run.segmentation_run).works.pluck(:id) : []
    else collection.works.pluck(:id)
    end
  end

  def self.sample_work_ids(collection, user)
    set = sample_set(collection)
    unless set
      created = SubjectHeadings::CreateSampleSet.new(collection: collection, user: user).call
      raise created.full_errors unless created.success?

      set = created.document_set
    end
    set.work_ids
  end
end
