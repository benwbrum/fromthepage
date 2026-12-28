require 'spec_helper'

describe Segmentation::Analyze do
  let!(:owner) { create(:unique_user, :owner, segmentation_enabled: true) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection, owner_user_id: owner.id, pages: []) }
  let!(:pages) do
    (1..4).map do |position|
      create(:page, work: work, position: position).tap do |page|
        create(:ai_transcription, page_id: page.id, status: :finished, source_text: "Text of page #{position}")
      end
    end
  end
  let!(:run) { create(:segmentation_run, work: work, user: owner, status: :analyzing, title_instructions: 'Title pattern: <date>') }
  let(:usage) { { prompt_token_count: 500, candidates_token_count: 20, thoughts_token_count: 300, finish_reason: 'STOP' } }
  let(:answers) { [] }
  let(:requests) { [] }

  before do
    allow(Segmentation::Lib::Gemini::SegmentHandler).to receive(:new) do |parts:, model:, thinking_level:|
      requests << { parts: parts, model: model, thinking_level: thinking_level }
      handler = instance_double(Segmentation::Lib::Gemini::SegmentHandler)
      answer = answers.shift
      answer.is_a?(Exception) ? allow(handler).to(receive(:perform).and_raise(answer)) : allow(handler).to(receive(:perform).and_return([answer, usage]))
      handler
    end
  end

  def analyze
    described_class.new(run: run).call
  end

  it 'sends every page’s AI transcript under its number, with the run’s instructions and settings' do
    answers << '{"items": [{"first_page": 1, "title": "1861, April 3"}, {"first_page": 3, "title": "1861, May 9"}]}'

    expect(analyze).to be_success
    request = requests.sole
    expect(request[:parts].first(4)).to eq((1..4).map { |n| { text: "# #{n}\n\nText of page #{n}\n" } })
    expect(request[:parts].last[:text]).to include("<instructions>\nTitle pattern: <date>\n</instructions>")
    expect(request).to include(model: SegmentationRun::MODEL, thinking_level: 'medium')
  end

  it 'replaces the run’s items with the answer and marks it ready' do
    create(:segmentation_run, work: work).segmentation_items.create!(page: pages[1], title: 'Another run’s item')
    run.segmentation_items.create!(page: pages[1], title: 'Stale')
    answers << '{"items": [{"first_page": 1, "title": "1861, April 3"}, {"first_page": 3, "title": "1861, May 9"}]}'

    result = analyze

    expect(result.items.map { |i| [i.page, i.ai_title, i.title, i.break_source, i.title_source] }).to eq([
      [pages[0], '1861, April 3', '1861, April 3', 'ai', 'ai'],
      [pages[2], '1861, May 9', '1861, May 9', 'ai', 'ai']
    ])
    expect(run.reload).to have_attributes(status: 'ready', error_message: nil)
    expect(run.analyzed_at).to be_present
    expect(SegmentationItem.where(title: 'Another run’s item')).to exist
  end

  it 'fails, keeping the run’s items, when the work’s pages changed during analysis' do
    run.segmentation_items.create!(page: pages[0], title: 'Kept')
    allow(Segmentation::Lib::Gemini::SegmentHandler).to receive(:new) do
      pages[3].update_columns(work_id: create(:work, collection: collection, pages: []).id)
      instance_double(Segmentation::Lib::Gemini::SegmentHandler, perform: ['{"items": [{"first_page": 1, "title": "New"}]}', usage])
    end

    result = analyze
    expect(result).not_to be_success
    expect(result.full_errors.message).to include('pages changed while it was being analyzed')
    expect(run.reload).to be_analyzing
    expect(run.segmentation_items.pluck(:title)).to eq(['Kept'])
  end

  it 'drops the answer when the run was discarded while Gemini was working' do
    run.segmentation_items.create!(page: pages[0], title: 'Kept')
    allow(Segmentation::Lib::Gemini::SegmentHandler).to receive(:new) do
      run.update_column(:status, 'discarded')
      instance_double(Segmentation::Lib::Gemini::SegmentHandler, perform: ['{"items": [{"first_page": 1, "title": "New"}]}', usage])
    end

    result = analyze
    expect(result).to be_success
    expect(result.items).to be_empty
    expect(run.reload).to be_discarded
    expect(run.segmentation_items.pluck(:title)).to eq(['Kept'])
  end

  it 'always starts an item on the first page, untitled if the answer skipped it' do
    answers << '{"items": [{"first_page": 2, "title": "Letter"}]}'

    items = analyze.items
    expect(items.map(&:page)).to eq([pages[0], pages[1]])
    expect(items.first).to have_attributes(ai_title: nil, title: nil, title_source: 'manual')
  end

  it 'logs each call with its page range, usage and answer' do
    answer = '{"items": [{"first_page": 1, "title": "Letter"}]}'
    answers << answer

    analyze

    log = run.segmentation_logs.sole
    expect(log).to have_attributes(work: work, page: nil, model: SegmentationRun::MODEL, status: 'finished',
                                   first_position: 1, last_position: 4, response: answer)
    expect(log.metadata).to include('prompt_token_count' => 500, 'finish_reason' => 'STOP')
  end

  it 'asks a window again once when its answer is unusable or incomplete' do
    incomplete = Segmentation::Lib::Gemini::SegmentHandler::IncompleteResponse.new('Gemini stopped early (MAX_TOKENS)', usage: usage.merge(finish_reason: 'MAX_TOKENS'))
    answers.push(incomplete, '{"items": [{"first_page": 1, "title": "Letter"}]}')

    expect(analyze).to be_success
    expect(run.segmentation_logs.order(:id).map { |l| [l.status, l.metadata['finish_reason']] }).to eq([%w[error MAX_TOKENS], %w[finished STOP]])
  end

  it 'does not ask again once the run is discarded' do
    incomplete = Segmentation::Lib::Gemini::SegmentHandler::IncompleteResponse.new('Gemini stopped early (MAX_TOKENS)', usage: usage)
    answers.push(incomplete, '{"items": [{"first_page": 1, "title": "Letter"}]}')
    # Analyzing when the window is first sent, discarded by the time it would be asked again
    allow_any_instance_of(described_class).to receive(:still_analyzing?).and_return(true, false)

    expect(analyze.items).to be_empty
    expect(requests.size).to eq(1)
  end

  it 'fails, keeping the run’s items, when a window fails twice' do
    run.segmentation_items.create!(page: pages[1], title: 'Earlier answer')
    answers.push('not json', '{"items": []')

    result = analyze

    expect(result).not_to be_success
    expect(result.full_errors).to be_a(Segmentation::Lib::ResponseParser::InvalidResponse)
    expect(run.segmentation_logs.pluck(:status)).to eq(%w[error error])
    expect(run.segmentation_items.pluck(:title)).to eq(['Earlier answer'])
  end

  it 'does not ask again after an HTTP error, which the handler has already retried' do
    answers.push(Faraday::BadRequestError.new('400', { status: 400 }))

    expect(analyze).not_to be_success
    expect(requests.size).to eq(1)
    expect(run.segmentation_logs.sole).to have_attributes(status: 'error', error_message: '400')
  end

  context 'with a work longer than one window' do
    before do
      stub_const('Segmentation::Lib::Windows::CORE', 2)
      stub_const('Segmentation::Lib::Windows::CONTEXT', 1)
    end

    it 'sends each window with its context and keeps each window’s answer for its own core' do
      allow(Segmentation::Lib::Windows).to receive(:plan).and_wrap_original { |m, n| m.call(n, core: 2, context: 1) }
      answers.push('{"items": [{"first_page": 1, "title": "A"}, {"first_page": 3, "title": "left B"}]}',
                   '{"items": [{"first_page": 3, "title": "B"}, {"first_page": 4, "title": "C"}]}')

      result = analyze

      expect(requests.map { |r| r[:parts].size - 1 }).to eq([3, 3])
      expect(requests.last[:parts].last[:text]).to start_with('These are pages 2–4 of a folder of 4 pages.')
      expect(result.items.map { |i| [i.page.position, i.title] }).to eq([[1, 'A'], [3, 'B'], [4, 'C']])
      expect(run.segmentation_logs.order(:id).pluck(:first_position, :last_position)).to eq([[1, 3], [2, 4]])
    end

    it 'sends no further window once the run is discarded' do
      allow(Segmentation::Lib::Windows).to receive(:plan).and_wrap_original { |m, n| m.call(n, core: 2, context: 1) }
      answers.push('{"items": [{"first_page": 1, "title": "A"}]}', '{"items": [{"first_page": 3, "title": "B"}]}')
      allow(Segmentation::Lib::ResponseParser).to receive(:parse).and_wrap_original do |m, *args|
        run.update_column(:status, 'discarded')
        m.call(*args)
      end

      result = analyze
      expect(result).to be_success
      expect(result.items).to be_empty
      expect(requests.size).to eq(1)
      expect(run.reload).to be_discarded
    end
  end

  it 'fails when the run’s work is gone' do
    run.update_columns(work_id: nil)

    expect(analyze.full_errors.message).to eq('The work for this run no longer exists')
  end
end
