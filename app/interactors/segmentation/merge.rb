# Joins a proposed work to the one before it while reviewing a split (#6161). An AI break is kept as removed, so
# splitting there again brings back its AI title; a break the owner added is deleted.
#
# @params run: required - a ready SegmentationRun
# @params user: required - must own the run's work
# @params item: required - one of the run's kept items, not the first
class Segmentation::Merge < ApplicationInteractor
  include Segmentation::Lib::Review

  attr_accessor :item

  def initialize(run:, user:, item:)
    @run = run
    @user = user
    @item = item

    super
  end

  def perform
    with_reviewable_run(@run, @user) do
      raise ArgumentError, 'That work is not part of this split' unless @item&.segmentation_run_id == @run.id && !@item.removed?
      raise ArgumentError, 'The first work has no work before it to join' if first_page?(@run, @item.page)

      @item.break_from_human? ? @item.destroy! : @item.update!(removed: true)
    end
  end
end
