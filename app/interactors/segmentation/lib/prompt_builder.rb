# Builds the Gemini request for one window of a work: each page's transcript under its sequence number,
# then the instructions. Tested as "template v2" on three test works (#6161):
# - content first and the question last; with long content first, models answer the question asked
# - pages are numbered by position, never database ID, which models drift on over long works
# - the owner's instructions say what an item is and how to title it; the fixed rules keep titles to that pattern
class Segmentation::Lib::PromptBuilder
  # Prefilled for owners, one line per part of the convention
  DEFAULT_INSTRUCTIONS = <<~TEXT.strip.freeze
    What an item is: One document, such as a letter or a case file, beginning on its first page.
    Title pattern: <document type>, <date>
    Where to find the title information: The heading or dateline on the item's first page.
    Examples: "Letter, 1862 March 12"; "Deed, 1859 June 3"
    If a placeholder has more than one value: Use the first one.
    If the information is missing or unreadable: Write "Undated" for a missing date and [illegible] for anything you cannot read.
  TEXT

  HEAD = "We're trying to help an archivist separate out the images from this digitized folder into their " \
         'respective items so they can be catalogued at the item level. Above are the AI-generated transcriptions ' \
         'of each page of the folder, in order, each of the page as plaintext, with the page number as a markdown ' \
         'header. Please analyze the text, find the probable first page of each item, and give each item a title.'.freeze

  RULES = <<~TEXT.strip.freeze
    Rules for titles:
    - Build each title from the item's own pages, taking the information from the place named above, not from elsewhere in the item.
    - Replace each <placeholder> with its value. Keep the pattern's other words and punctuation exactly, and add nothing else.
    - Values are names, numbers and dates only: leave out roles and descriptions (such as executor, assignee or alias), notes in parentheses, and alternative spellings.
    - If the information is missing or unreadable, follow the instruction for missing information instead of guessing.
  TEXT

  ANSWER = 'Respond with only a JSON object of the form {"items": [{"first_page": <page number>, "title": "<title>"}, ...]} ' \
           'in ascending page order, and nothing else.'.freeze

  # @params pages: required - [[position, text], ...] in position order
  # @params total_pages: required - the work's page count, for the window note
  # @params instructions: optional - the owner's title instructions (DEFAULT_INSTRUCTIONS if blank)
  def initialize(pages:, total_pages:, instructions: nil)
    @pages = pages
    @total_pages = total_pages
    @instructions = instructions.presence || DEFAULT_INSTRUCTIONS
  end

  # Gemini content parts: one per page, then the question
  def parts
    @pages.map { |position, text| { text: "# #{position}\n\n#{text}\n" } } + [{ text: question }]
  end

  def question
    [window_note, HEAD, "The project owner gave these instructions:\n<instructions>\n#{@instructions.strip}\n</instructions>",
     RULES, ANSWER].compact.join("\n\n")
  end

  private

  # Only for a window of a longer work: where it sits, and that its edges may cut an item
  def window_note
    first = @pages.first&.first
    last = @pages.last&.first
    return if first.nil? || (first == 1 && last == @total_pages)

    note = "These are pages #{first}–#{last} of a folder of #{@total_pages} pages."
    note += " Page #{first} may continue an item that began on an earlier page; include it only if it begins a new item." if first > 1
    note += " The last item may continue after page #{last}." if last < @total_pages
    note
  end
end
