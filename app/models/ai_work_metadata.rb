# == Schema Information
#
# Table name: ai_work_metadata
#
#  id                         :bigint           not null, primary key
#  generation_configuration   :text(16777215)
#  metadata                   :text(4294967295)
#  metadata_json              :text(65535)
#  model                      :string(255)      not null
#  prompt                     :text(16777215)
#  reasoning                  :text(16777215)
#  reviewed_at                :datetime
#  status                     :string(255)      default("new")
#  subject_heading_candidates :text(16777215)
#  created_at                 :datetime         not null
#  updated_at                 :datetime         not null
#  ai_work_metadata_run_id    :bigint
#  work_id                    :integer          not null
#
# Indexes
#
#  index_ai_work_metadata_on_ai_work_metadata_run_id  (ai_work_metadata_run_id)
#  index_ai_work_metadata_on_status                   (status)
#  index_ai_work_metadata_on_work_id                  (work_id)
#
# Foreign Keys
#
#  fk_rails_...  (ai_work_metadata_run_id => ai_work_metadata_runs.id) ON DELETE => nullify
#  fk_rails_...  (work_id => works.id) ON DELETE => cascade
#
class AiWorkMetadata < ApplicationRecord
  self.table_name = 'ai_work_metadata'

  # Before changing either model, read the warning in lib/gemini/model_support.rb (caching and thinking cost, #6139).
  DEFAULT_MODEL = 'gemini-3.7-flash'
  # 3.7 found more of the cataloged headings than 3.6 on a complete 15,626-heading vocabulary (#6139)
  SUBJECT_HEADING_MODEL = 'gemini-3.7-flash'
  MAX_FAILED_ERRORS = 100
  # Where a split draft's title suggestion is kept in metadata (#6161)
  SUGGESTED_TITLE_KEY = 'suggested_title'.freeze
  # The prompt column is MEDIUMTEXT (#6145)
  MAX_PROMPT_BYTES = 16.megabytes - 1

  # The work's text makes the draft prompt too long to store
  class PromptTooLong < StandardError; end
  FE_COLOR_STATUSES = {
    finished: '#6C2',
    in_progress: '#F0E68C',
    failed: '#CC4444',
    not_started: '#FFFFFF'
  }.freeze

  belongs_to :work
  belongs_to :ai_work_metadata_run, optional: true
  # AI subject heading suggestions, keyed by subject heading field id like metadata_json:
  # { '<field id>' => [{ 'heading' => ..., 'uri' => ... }, ...] }
  serialize :subject_heading_candidates, coder: JSON
  serialize :generation_configuration, coder: JSON
  has_one :collection, through: :work

  # TODO: We need to upgrade our DB version to utilize native json column field.
  # Right now we are technically using long-text field and serializing to JSON
  if (col = columns_hash['metadata']) &&
    !col.sql_type_metadata.sql_type.match?(/\bjson\b/i)
    serialize :metadata, coder: JSON
  end

  if (col = columns_hash['metadata_json']) &&
    !col.sql_type_metadata.sql_type.match?(/\bjson\b/i)
    serialize :metadata_json, coder: JSON
  end

  validates :model, presence: true

  enum :status, {
    new: 'new',
    processing: 'processing',
    finished: 'finished',
    error: 'error'
  }, prefix: :status

  scope :active, -> { where(status: %i[new processing]) }

  def draft_fields
    return AiWorkMetadata::Lib::Configuration.fields(generation_configuration) if generation_configuration

    collection.metadata_fields.order(:line_number, :position)
  end

  def self.validate_generation_model!(model)
    raise ArgumentError, 'AI Draft Metadata generation only supports Gemini models' unless model.to_s.start_with?('gemini-')

    model
  end

  # Retain provider attribution for historical drafts; generation only supports Gemini.
  def engine
    self.class.engine_for_model(model)
  end

  def self.engine_for_model(model)
    model_name = model.to_s

    return 'claude' if model_name.start_with?('claude')
    return 'openai' if model_name.start_with?('gpt', 'o1', 'o3', 'o4', 'chatgpt')

    'gemini'
  end

  CollectionStats = Struct.new(
    :works_count, :ai_work_metadata_count, :queued_count, :finished_count,
    :failed_count, :not_started_count, :failed_records, :failed_hidden_count,
    :total_token_count,
    keyword_init: true
  )

  def self.stats_for_collection(collection)
    works = collection.works.reorder(nil)

    latest_per_work = where(work_id: works.select(:id))
      .select('MAX(id) AS id')
      .group(:work_id)

    latest_ai_work_metadata = joins("INNER JOIN (#{latest_per_work.to_sql}) latest ON latest.id = ai_work_metadata.id")

    ai_work_metadata_count, new_count, processing_count, finished_count, error_count =
      latest_ai_work_metadata.pick(
        Arel.sql('COUNT(*)'),
        Arel.sql("SUM(CASE WHEN ai_work_metadata.status = 'new' THEN 1 ELSE 0 END)"),
        Arel.sql("SUM(CASE WHEN ai_work_metadata.status = 'processing' THEN 1 ELSE 0 END)"),
        Arel.sql("SUM(CASE WHEN ai_work_metadata.status = 'finished' THEN 1 ELSE 0 END)"),
        Arel.sql("SUM(CASE WHEN ai_work_metadata.status = 'error' THEN 1 ELSE 0 END)")
      )

    works_count = works.count
    ai_work_metadata_count = ai_work_metadata_count.to_i
    failed_count = error_count.to_i

    failed_records = latest_ai_work_metadata
      .where(status: :error)
      .includes(:work)
      .order(updated_at: :desc)
      .limit(MAX_FAILED_ERRORS)

    total_token_count = latest_ai_work_metadata
      .where(status: :finished)
      .sum("COALESCE(JSON_EXTRACT(metadata, '$.total_token_count'), 0)")

    CollectionStats.new(
      works_count: works_count,
      ai_work_metadata_count: ai_work_metadata_count,
      queued_count: new_count.to_i + processing_count.to_i,
      finished_count: finished_count.to_i,
      failed_count: failed_count,
      not_started_count: works_count - ai_work_metadata_count,
      failed_records: failed_records,
      failed_hidden_count: [0, failed_count - failed_records.size].max,
      total_token_count: total_token_count
    )
  end

  # Draft values keyed by field id, as metadata_json, plus the subject headings suggested for each
  # subject heading field (from the separate subject heading prompt) as arrays of heading text.
  def draft_values
    values = metadata_json.is_a?(Hash) ? metadata_json.dup : {}
    return values unless subject_heading_candidates.is_a?(Hash)

    subject_heading_candidates.each do |field_id, candidates|
      headings = Array(candidates).filter_map { |candidate| candidate['heading'] if candidate.is_a?(Hash) }
      values[field_id.to_s] = headings if headings.any?
    end
    values
  end

  # Sample set stage shown on the AI settings tab
  def sample_status
    return 'reviewed' if status_finished? && reviewed_at.present?
    return 'ready' if status_finished?
    return 'failed' if status_error?
    return 'queued' if status_new?

    'drafting'
  end

  # A finished draft where the model returned no values for any field (e.g. it was given a blank
  # document). It isn't an error, but it should be re-runnable like one.
  def blank_result?
    return false unless status_finished?
    draft_values.values.all?(&:blank?)
  end

  def regenerable?
    status_new? || status_error? || blank_result?
  end

  # A better title the draft of a split work suggested, if any (#6161)
  def suggested_title
    metadata[SUGGESTED_TITLE_KEY].presence if metadata.is_a?(Hash)
  end

  # Marks the draft failed with a sanitized message, without saving it
  def assign_error(message)
    self.status = :error
    self.metadata = (metadata.is_a?(Hash) ? metadata : {}).merge('error_message' => AiTranscription::Lib::ErrorMessageSanitizer.sanitize(message))
  end

  def error_message
    return if metadata.blank? || !metadata.is_a?(Hash)

    AiTranscription::Lib::ErrorMessageSanitizer.sanitize(metadata['error_message'])
  end

  def short_error_message
    message = error_message.presence || 'Error details not provided'
    message.truncate(220)
  end
end
