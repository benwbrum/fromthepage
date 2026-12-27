# Long works are sent to Gemini in windows (#6161). Each window has a core of pages it decides, plus CONTEXT
# pages on each side that it sees but doesn't decide; the windows' answers are stitched by core. On a
# 1,125-frame reel and a 746-frame reel, 2–4 windows matched the whole-work answer exactly, and neighbouring
# windows agreed on every break in the pages they shared.
module Segmentation::Lib::Windows
  CORE = 600
  CONTEXT = 30

  Window = Struct.new(:core, :seen) do
    def owns?(position) = core.cover?(position)
  end

  module_function

  # Windows for a work of page_count pages. Works that fit in one core plus its context are one window; a short
  # last core (under a third of CORE) joins the one before rather than being sent on its own.
  def plan(page_count, core: CORE, context: CONTEXT)
    return [] if page_count < 1
    return [Window.new(1..page_count, 1..page_count)] if page_count <= core + context

    cores = (1..page_count).each_slice(core).map { |slice| slice.first..slice.last }
    if cores.last.size < core / 3
      short = cores.pop
      cores[-1] = cores[-1].first..short.last
    end
    cores.map { |c| Window.new(c, [c.first - context, 1].max..[c.last + context, page_count].min) }
  end

  # Keeps each window's items whose first page lies in its core.
  # answers: [[window, [{ first_page:, title: }, ...]], ...]
  def stitch(answers)
    answers.flat_map { |window, items| items.select { |item| window.owns?(item[:first_page]) } }
           .uniq { |item| item[:first_page] }
           .sort_by { |item| item[:first_page] }
  end
end
