# Starts a new work at a page while reviewing a split (#6161). Where the AI proposed a break that the owner
# merged away, the break comes back with its AI title; anywhere else it is the owner's own break, untitled
# until they enter one. A title can be given to restore an earlier one (undo).
#
# @params run: required - a ready SegmentationRun
# @params user: required - must own the run's work
# @params page: required - a page of the run's work, not its first
# @params title: optional - the title to give the new work, instead of the AI's or none
class Segmentation::Split < ApplicationInteractor
  include Segmentation::Lib::Review

  attr_accessor :item

  def initialize(run:, user:, page:, title: nil)
    @run = run
    @user = user
    @page = page
    @title = title

    super
  end

  def perform
    with_reviewable_run(@run, @user) do
      raise ArgumentError, 'That page is not in this work' unless @page&.work_id == @run.work_id
      raise ArgumentError, 'The first page always starts a work' if first_page?(@run, @page)

      @item = @run.segmentation_items.find_or_initialize_by(page: @page)
      raise ArgumentError, 'A work already starts on that page' if @item.persisted? && !@item.removed?

      @item.break_source = :human if @item.new_record?
      @item.removed = false
      @item.assign_title(@title.nil? ? @item.ai_title : @title)
      @item.save!
    end
  end
end
