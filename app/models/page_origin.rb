# == Schema Information
#
# Table name: page_origins
#
#  id                  :bigint           not null, primary key
#  original_position   :integer          not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  page_id             :integer          not null
#  segmentation_run_id :bigint           not null
#
# Indexes
#
#  index_page_origins_on_page_id              (page_id) UNIQUE
#  index_page_origins_on_segmentation_run_id  (segmentation_run_id)
#
# Foreign Keys
#
#  fk_rails_...  (page_id => pages.id) ON DELETE => cascade
#  fk_rails_...  (segmentation_run_id => segmentation_runs.id) ON DELETE => cascade
#
# Where a page split off into a new work came from (#6161): the split that first moved it out of the uploaded work,
# and its position there. Pages keep their origin through reorders and later splits; pages added afterwards have
# none. The run's source_* snapshot names the original work.
class PageOrigin < ApplicationRecord
  belongs_to :page
  belongs_to :segmentation_run
end
