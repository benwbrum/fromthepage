# Asks Gemini where each item in a run's work starts and what to call it, then replaces the run's items with
# the answer (#6161). The work's pages are sent in position order, numbered 1..n, with their AI transcripts;
# a long work is sent in windows that are stitched together (Segmentation::Lib::Windows). Every Gemini call is
# logged as a SegmentationLog with its token counts.
#
# A window whose answer is incomplete or unusable is asked once more before the run fails. If the owner discards
# the run while Gemini is working, no further window or retry is sent, the answer is dropped and the run stays
# discarded. Otherwise, if the work's
# pages were added, removed or reordered meanwhile, the answer no longer fits them and the run fails.
#
# @params run: required - a SegmentationRun whose work's pages have been AI-transcribed
class Segmentation::Analyze < ApplicationInteractor
  ATTEMPTS_PER_WINDOW = 2

  attr_accessor :items

  def initialize(run:)
    @run = run

    super
  end

  def perform
    @work = @run.work || raise(ArgumentError, 'The work for this run no longer exists')

    @pages = @work.pages.reorder(:position).includes(:finished_ai_transcription, :alto_transcription).to_a
    raise ArgumentError, 'This work has too few pages to split' if @pages.size < 2

    windows = Segmentation::Lib::Windows.plan(@pages.size)
    answers = windows.map { |window| [window, ask(window)] }
    return @items = [] if answers.any? { |_window, items| items.nil? }

    found = Segmentation::Lib::Windows.stitch(answers)
    # The work's first page always starts an item, even if the answer skipped it (e.g. as a leader frame)
    found.unshift({ first_page: 1, title: nil }) unless found.first&.dig(:first_page) == 1

    save_items(found)
  end

  private

  # The window's items, or nil if the run was discarded before it could be sent
  def ask(window)
    return unless still_analyzing?

    seen = @pages[(window.seen.first - 1)..(window.seen.last - 1)]
    parts = Segmentation::Lib::PromptBuilder.new(
      pages: seen.each_with_index.map { |page, i| [window.seen.first + i, page.ai_plaintext.to_s] },
      total_pages: @pages.size,
      instructions: @run.title_instructions
    ).parts

    attempt = 0
    begin
      attempt += 1
      answer, usage = Segmentation::Lib::Gemini::SegmentHandler.new(
        parts: parts, model: @run.model, thinking_level: @run.thinking_level
      ).perform
      items = Segmentation::Lib::ResponseParser.parse(answer, window.seen)
      log(window, :finished, usage: usage, response: answer)
      items
    rescue Segmentation::Lib::Gemini::SegmentHandler::IncompleteResponse, Segmentation::Lib::ResponseParser::InvalidResponse => e
      usage, answer = e.usage, e.answer if e.is_a?(Segmentation::Lib::Gemini::SegmentHandler::IncompleteResponse)
      log(window, :error, usage: usage, response: answer, error: e)
      raise if attempt >= ATTEMPTS_PER_WINDOW
      return unless still_analyzing?

      retry
    rescue StandardError => e
      log(window, :error, error: e)
      raise
    end
  end

  def log(window, status, usage: nil, response: nil, error: nil)
    @run.segmentation_logs.create!(
      work: @work,
      model: @run.model,
      status: status,
      metadata: usage || {},
      response: response,
      error_message: error && AiTranscription::Lib::ErrorMessageSanitizer.sanitize(error.message).truncate(10_000),
      first_position: window.seen.first,
      last_position: window.seen.last
    )
  end

  # Each window and retry is paid, so it is sent only while the owner hasn't discarded the run
  def still_analyzing?
    SegmentationRun.where(id: @run.id, status: :analyzing).exists?
  end

  def save_items(found)
    now = Time.current
    rows = found.map do |item|
      { segmentation_run_id: @run.id, page_id: @pages[item[:first_page] - 1].id,
        ai_title: item[:title], title: item[:title],
        break_source: 'ai', title_source: item[:title] ? 'ai' : 'manual',
        created_at: now, updated_at: now }
    end

    saved = ActiveRecord::Base.transaction do
      next false unless @run.lock!.analyzing?
      unless @work.pages.reorder(:position).pluck(:id) == @pages.map(&:id)
        raise ArgumentError, "This work's pages changed while it was being analyzed. Please start again."
      end

      @run.segmentation_items.delete_all
      SegmentationItem.insert_all!(rows)
      @run.update!(status: :ready, analyzed_at: now, error_message: nil)
    end
    @items = saved ? @run.items.to_a : []
  end
end
