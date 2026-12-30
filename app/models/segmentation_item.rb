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
#  removed             :boolean          default(FALSE), not null
#  segmentation_run_id :bigint           not null
#  work_id             :integer
#
# Indexes
#
#  index_segmentation_items_on_page_id                          (page_id)
#  index_segmentation_items_on_segmentation_run_id_and_page_id  (segmentation_run_id,page_id) UNIQUE
#  index_segmentation_items_on_work_id                          (work_id)
#
# Foreign Keys
#
#  fk_rails_...  (page_id => pages.id) ON DELETE => cascade
#  fk_rails_...  (segmentation_run_id => segmentation_runs.id) ON DELETE => cascade
#  fk_rails_...  (work_id => works.id) ON DELETE => nullify
#
# A work proposed by a SegmentationRun, identified by its first page; the item runs until the next kept item's
# first page. ai_title is the AI's draft and never changes; title is what the owner reviews and edits.
#
# When the owner merges an AI break away, its item is kept as removed rather than deleted, so splitting there
# again (or undoing the merge) brings back the AI's title. Breaks the owner added are deleted when merged.
#
# title_source follows the title: ai while it matches the AI's draft, edited once changed, manual when the AI
# had no title for this break or the title is blank (the owner must enter one).
#
# Once the works are created (Segmentation::CreateWorks), work is the work the item became.
class SegmentationItem < ApplicationRecord
  TITLE_LIMIT = 1028

  belongs_to :segmentation_run
  belongs_to :page
  belongs_to :work, optional: true

  enum :break_source, { ai: 'ai', human: 'human' }, prefix: :break_from
  enum :title_source, { ai: 'ai', edited: 'edited', manual: 'manual' }, prefix: :title_from

  validates :ai_title, :title, length: { maximum: TITLE_LIMIT }

  scope :kept, -> { where(removed: false) }

  # Sets the reviewed title, tidied like the AI's titles, and where it came from
  def assign_title(text)
    self.title = text.to_s.squish.truncate(TITLE_LIMIT, omission: '').presence
    self.title_source = if title.nil? || ai_title.nil? then :manual
    elsif title == ai_title then :ai
    else :edited
    end
  end

  # What the review screen needs to draw and edit this item
  def review_json
    { id: id, page_id: page_id, title: title.to_s, ai_title: ai_title, title_source: title_source, break_source: break_source }
  end
end
