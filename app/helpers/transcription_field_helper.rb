# frozen_string_literal: true

module TranscriptionFieldHelper
  def field_input_type_options(input_types)
    labels = {
      'text' => t('transcription_field.input_types.text'),
      'select' => t('transcription_field.input_types.select'),
      'date' => t('transcription_field.input_types.date'),
      'multiselect' => t('transcription_field.input_types.multiselect'),
      'textarea' => t('transcription_field.input_types.textarea'),
      'instruction' => t('transcription_field.input_types.instruction'),
      'alt text' => t('transcription_field.input_types.alt_text'),
      'description' => t('transcription_field.input_types.description'),
      'spreadsheet' => t('transcription_field.input_types.spreadsheet'),
      'subject_headings' => t('transcription_field.input_types.subject_headings'),
      'numeric' => t('transcription_field.input_types.numeric'),
      'checkbox' => t('transcription_field.input_types.checkbox')
    }
    input_types.map { |input_type| [labels.fetch(input_type), input_type] }
  end

  def metadata_field_order(collection)
    @fields = collection.metadata_fields.order(:line_number).order(:position).group_by(&:line_number)
  end

  # Options rendered into the page: saved values and AI-suggested headings, so they stay selectable even
  # when they are no longer in the vocabulary. The rest of the vocabulary is searched as the user types.
  def subject_heading_options(selected, suggested = [])
    (Array(selected) | Array(suggested)).compact_blank
  end

  # Uses the page's collection or document set, so the search is authorized the same way as the form
  def subject_heading_search_path(field)
    collection = @collection || field.collection
    collection_subject_headings_search_path(collection.owner, collection, field, work_id: @work&.id)
  end

  # Headings the work's finished AI drafts suggest for a subject heading field
  def ai_suggested_headings(field)
    return [] unless @work&.ai_metadata_draft_available?

    @work.finished_ai_work_metadata_by_engine.values.flat_map { |draft| Array(draft.draft_values[field.id.to_s]) }.uniq
  end

  def field_layout(array)
    count = array.count
    @width = (100.0 / count).round(5) unless count.nil?
    ids = array.map(&:id)
    @values = []
    @values = ids.map { |id| @page&.table_cells&.find_by(transcription_field_id: id) }

    @field_array = array.zip(@values)
  end
end
