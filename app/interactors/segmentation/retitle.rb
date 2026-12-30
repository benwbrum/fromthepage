# Changes the title of a proposed work while reviewing a split (#6161). Giving the AI's title back restores it.
#
# @params run: required - a ready SegmentationRun
# @params user: required - must own the run's work
# @params item: required - one of the run's kept items
# @params title: required - blank leaves the work untitled, which the owner must fix before works are created
class Segmentation::Retitle < ApplicationInteractor
  include Segmentation::Lib::Review

  attr_accessor :item

  def initialize(run:, user:, item:, title:)
    @run = run
    @user = user
    @item = item
    @title = title

    super
  end

  def perform
    with_reviewable_run(@run, @user) do
      # Read under the run's lock: another change may have merged or deleted it since it was loaded
      @item = @item && @run.segmentation_items.find_by(id: @item.id)
      raise ArgumentError, 'That work is not part of this split' if @item.nil? || @item.removed?

      @item.assign_title(@title)
      @item.save!
    end
  end
end
