# == Schema Information
#
# Table name: segmentation_items
#
#  id                  :bigint           not null, primary key
#  ai_title            :string(1028)
#  break_source        :string(255)      default("ai"), not null
#  title               :string(1028)
#  title_source        :string(255)      default("ai"), not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  page_id             :integer          not null
#  segmentation_run_id :bigint           not null
#
# Indexes
#
#  index_segmentation_items_on_page_id                          (page_id)
#  index_segmentation_items_on_segmentation_run_id_and_page_id  (segmentation_run_id,page_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (page_id => pages.id) ON DELETE => cascade
#  fk_rails_...  (segmentation_run_id => segmentation_runs.id) ON DELETE => cascade
#
# A work proposed by a SegmentationRun, identified by its first page; the item runs until the next item's
# first page. ai_title is the AI's draft and never changes; title is what the owner reviews and edits.
class SegmentationItem < ApplicationRecord
  TITLE_LIMIT = 1028

  belongs_to :segmentation_run
  belongs_to :page

  enum :break_source, { ai: 'ai', human: 'human' }, prefix: :break_from
  enum :title_source, { ai: 'ai', edited: 'edited', manual: 'manual' }, prefix: :title_from

  validates :ai_title, :title, length: { maximum: TITLE_LIMIT }
end
