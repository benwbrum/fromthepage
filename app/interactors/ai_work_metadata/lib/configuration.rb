# The project settings used to build and validate a work-level draft.
class AiWorkMetadata::Lib::Configuration
  Field = Struct.new(:id, :label, :input_type, :options, keyword_init: true)

  def self.capture(collection)
    fields = collection.metadata_fields.includes(:subject_heading_inventory).order(:line_number, :position, :id)
    {
      'instructions' => collection.description_instructions.to_s,
      'fields' => fields.map do |field|
        definition = field.attributes.slice('id', 'label', 'input_type', 'options')
        if field.subject_headings?
          inventory = field.subject_heading_inventory
          definition.merge!(
            'subject_heading_instructions' => field.subject_heading_instructions,
            'inventory_id' => inventory&.id,
            'inventory_updated_at' => inventory&.updated_at&.iso8601(6)
          )
        end
        definition
      end
    }
  end

  def self.fields(snapshot)
    snapshot.fetch('fields').map do |definition|
      Field.new(**definition.slice('id', 'label', 'input_type', 'options').symbolize_keys)
    end
  end
end
