require 'spec_helper'

describe AiWorkMetadata::Lib::PromptBuilder do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id, works: []) }
  let!(:work) { create(:work, collection: collection) }
  let!(:page) do
    create(:page, :transcribed, work: work,
           xml_text: "<?xml version='1.0' encoding='UTF-8'?><page><p>This is the transcribed page text.</p></page>")
  end

  let!(:text_field) do
    create(:transcription_field, :as_metadata, :text_field,
           label: 'Title', collection: collection, position: 1, line_number: 1)
  end

  let(:prompt) { described_class.new(work: work).build }

  it 'includes the field id and label' do
    expect(prompt).to include(text_field.id.to_s)
    expect(prompt).to include('Title')
  end

  it 'includes the document text' do
    expect(prompt).to include('This is the transcribed page text.')
  end

  context 'when the work has only an AI transcription' do
    let!(:page) { create(:page, status: :new, work: work) }

    before { create(:ai_transcription, page_id: page.id, status: :finished, source_text: 'AI transcribed page text.') }

    it 'uses the AI transcription, labelled as machine transcription' do
      expect(prompt).to include("Document text (some or all of it is machine transcription and may contain errors):\nAI transcribed page text.")
    end
  end

  context 'when pages have AI drafts but no human transcription' do
    let!(:ai_page) { create(:page, work: work, xml_text: nil) }
    let!(:blank_page) { create(:page, work: work, xml_text: nil, status: :blank) }

    before do
      create(:ai_transcription, page_id: ai_page.id, status: :finished, source_text: 'AI drafted page text.')
      create(:ai_transcription, page_id: blank_page.id, status: :finished, source_text: 'Blank page AI text.')
      create(:ai_transcription, page_id: page.id, status: :finished, source_text: 'Ignored AI text.')
    end

    it 'falls back to the AI draft text' do
      expect(prompt).to include('AI drafted page text.')
    end

    it 'prefers the human transcription when one exists' do
      expect(prompt).to include('This is the transcribed page text.')
      expect(prompt).not_to include('Ignored AI text.')
    end

    it 'skips pages marked blank' do
      expect(prompt).not_to include('Blank page AI text.')
    end
  end

  context 'when a page has an unfinished AI draft only' do
    let!(:ai_page) { create(:page, work: work, xml_text: nil) }

    before { create(:ai_transcription, page_id: ai_page.id, status: :processing, source_text: 'Unfinished AI text.') }

    it 'does not include the unfinished draft' do
      expect(prompt).not_to include('Unfinished AI text.')
    end
  end

  it 'includes an example JSON block keyed by field id' do
    expect(prompt).to include("\"#{text_field.id}\": \"extracted text\"")
  end

  context 'when a select field with options exists' do
    let!(:select_field) do
      create(:transcription_field, :as_metadata, :select_field,
             label: 'County', options: 'Beaver;Box Elder',
             collection: collection, position: 2, line_number: 2)
    end

    it 'lists the options in the field description' do
      expect(prompt).to include('options: ["Beaver","Box Elder"]')
    end

    it 'uses the first option as the example value' do
      expect(prompt).to include("\"#{select_field.id}\": \"Beaver\"")
    end
  end

  context 'when select and multiselect options contain commas' do
    let!(:select_field) do
      create(:transcription_field, :as_metadata, :select_field,
             label: 'Agency', options: 'Education, Oklahoma State Department of;Tourism, Oklahoma Department of',
             collection: collection, position: 2, line_number: 2)
    end
    let!(:multiselect_field) do
      create(:transcription_field, :as_metadata,
             label: 'Places', input_type: 'multiselect', options: "Tulsa, Oklahoma\r\nNorman, Oklahoma",
             collection: collection, position: 3, line_number: 3)
    end

    it 'keeps each select option whole' do
      expect(prompt).to include('options: ["Education, Oklahoma State Department of","Tourism, Oklahoma Department of"]')
    end

    it 'splits multiselect options on line breaks only' do
      expect(prompt).to include('options: ["Tulsa, Oklahoma","Norman, Oklahoma"]')
    end
  end

  context 'when an instruction field exists' do
    let!(:instruction_field) do
      create(:transcription_field, :as_metadata, :instruction_field,
             label: 'Please be concise', collection: collection, position: 3, line_number: 3)
    end

    it 'includes the instruction text but excludes it from the example JSON' do
      expect(prompt).to include('Instruction: Please be concise')
      expect(prompt).not_to include("\"#{instruction_field.id}\":")
    end
  end

  context 'when the collection has description instructions' do
    let!(:collection) { create(:collection, owner_user_id: owner.id, works: [], description_instructions: 'Focus on names and dates.') }

    it 'includes the additional instructions' do
      expect(prompt).to include('Focus on names and dates.')
    end
  end

  context 'when the collection has a subject heading field' do
    let!(:subject_field) do
      create(:transcription_field, :as_metadata, label: 'Subject Headings', input_type: 'subject_headings',
                                                 collection: collection, position: 2, line_number: 2)
    end

    it 'leaves it out, since subject headings are generated separately' do
      expect(prompt).not_to include(subject_field.id.to_s)
      expect(prompt).not_to include('Subject Headings')
    end
  end

  context 'when the prompt is too long to store' do
    before { stub_const('AiWorkMetadata::MAX_PROMPT_BYTES', 100) }

    it 'raises PromptTooLong with the size and the limit' do
      expect { prompt }.to raise_error(AiWorkMetadata::PromptTooLong, /too long for an AI metadata draft .*the limit is 0 MB/)
    end
  end

  context 'with the title the owner reviewed while splitting the work (#6161)' do
    let(:prompt) { described_class.new(work: work, reviewed_title: 'Letter, Ellen Austin to Charles Austin').build }

    it 'gives the title as context and asks for a suggested title separately' do
      expect(prompt).to include('titled this document "Letter, Ellen Austin to Charles Austin"')
      expect(prompt).to include('Also return the key "suggested_title"')
      expect(prompt).to include('"suggested_title": null')
    end
  end

  it 'asks for no suggested title without a reviewed title' do
    expect(prompt).not_to include('suggested_title')
  end
end
