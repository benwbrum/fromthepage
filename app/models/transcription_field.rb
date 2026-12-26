# frozen_string_literal: true

# == Schema Information
#
# Table name: transcription_fields
#
#  id            :integer          not null, primary key
#  bottom_offset :float(24)        default(1.0)
#  field_type    :string(255)      default("transcription")
#  input_type    :string(255)
#  label         :string(255)
#  line_number   :integer
#  options       :text(65535)
#  page_number   :integer
#  percentage    :integer
#  position      :integer
#  row_highlight :boolean          default(FALSE)
#  starting_rows :integer
#  top_offset    :float(24)        default(0.0)
#  collection_id :integer
#
class TranscriptionField < ApplicationRecord
  belongs_to :collection, optional: true

  acts_as_list scope: :collection

  has_many :table_cells
  has_many :spreadsheet_columns, -> { order 'position' }, dependent: :destroy
  has_one :subject_heading_inventory, dependent: :destroy
  has_one :subject_heading_validation, dependent: :destroy

  def subject_headings?
    field_type == FieldType::METADATA && input_type == 'subject_headings'
  end

  # Options as the field forms present them: multiselect options are one per line, all other option lists
  # (select fields, spreadsheet columns) are separated by semicolons. Options may themselves contain commas.
  def self.option_list(options, input_type)
    return [] if options.blank?

    separator = input_type.to_s == 'multiselect' ? /[\r\n]+/ : ';'
    options.split(separator).map(&:strip).reject(&:blank?)
  end

  validates :options, presence: true, if: Proc.new { |field| field.input_type == 'select' }, on: [:create, :update]
  validates :percentage, numericality: { allow_nil: true, greater_than: 0, less_than_or_equal_to: 100 }
  validates :subject_heading_instructions, length: { maximum: 20_000 }
  validates :page_number, numericality: { allow_nil: true, greater_than: 0, less_than_or_equal_to: 1000 }
  validates :label, format: { without: /[\[\]]/, message: "cannot contain '[' or ']'" }

  # TODO: Use enum
  module FieldType
    TRANSCRIPTION = 'transcription'
    METADATA = 'metadata'
  end

  TRANSCRIPTION_INPUTS = ['text', 'select', 'date', 'textarea',
                          'description', 'instruction', 'spreadsheet', 'alt text'].freeze
  METADATA_INPUTS = ['text', 'select', 'date', 'multiselect', 'textarea', 'instruction', 'alt text', 'subject_headings'].freeze
end
