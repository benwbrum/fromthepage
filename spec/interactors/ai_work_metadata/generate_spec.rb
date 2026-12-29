require 'spec_helper'

describe AiWorkMetadata::Generate do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection) }
  let!(:text_field) do
    create(:transcription_field, :as_metadata, :text_field,
           label: 'Title', collection: collection, position: 1, line_number: 1)
  end

  let!(:ai_work_metadata) do
    create(:ai_work_metadata, work_id: work.id, model: model, prompt: 'Sample prompt', status: :processing,
                              metadata_json: nil, reasoning: nil)
  end

  let(:model) { AiWorkMetadata::DEFAULT_MODEL }
  let(:response_json) { { text_field.id.to_s => 'A great title' }.to_json }
  let(:handler_response) { [response_json, 'because reasons', { 'total_token_count' => 42 }, nil] }

  let(:result) { described_class.new(ai_work_metadata: ai_work_metadata).call }

  before do
    Current.user = owner
    allow_any_instance_of(AiWorkMetadata::Lib::Gemini::GenerateHandler).to receive(:perform).and_return(handler_response)
  end

  context 'when the response is valid JSON matching the expected fields' do
    it 'stores the parsed metadata_json, reasoning, and metadata' do
      expect(result.success?).to be_truthy
      ai_work_metadata.reload
      expect(ai_work_metadata.metadata_json).to eq({ text_field.id.to_s => 'A great title' })
      expect(ai_work_metadata.reasoning).to eq('because reasons')
      expect(ai_work_metadata.metadata).to eq({ 'total_token_count' => 42 })
    end
  end

  context 'when the main call is served partly from a context cache' do
    let(:handler_response) { [response_json, '', { 'total_token_count' => 42, 'cached_content_token_count' => 30 }, nil] }

    it 'records the cached token count without any subject heading field' do
      expect(result.success?).to be_truthy
      expect(ai_work_metadata.reload.metadata['cached_token_count']).to eq(30)
    end
  end

  it 'validates work-level responses against the field options saved with the prompt' do
    text_field.update!(input_type: 'select', options: 'A great title')
    ai_work_metadata.update!(generation_configuration: AiWorkMetadata::Lib::Configuration.capture(collection))
    text_field.update!(options: 'A different title')
    create(:transcription_field, :as_metadata, :text_field, collection: collection, label: 'New field')

    expect(result.success?).to be(true)
    expect(ai_work_metadata.reload.metadata_json).to eq(text_field.id.to_s => 'A great title')
  end

  it 'calls the Gemini handler with the stored model and prompt' do
    handler = instance_double(AiWorkMetadata::Lib::Gemini::GenerateHandler, perform: handler_response)
    expect(AiWorkMetadata::Lib::Gemini::GenerateHandler).to receive(:new)
      .with(model: model, prompt: 'Sample prompt').and_return(handler)

    expect(result.success?).to be_truthy
  end

  %w[claude-sonnet-4-6 gpt-4o unknown-model].each do |unsupported_model|
    context "when a queued record uses #{unsupported_model}" do
      let(:model) { unsupported_model }

      it 'fails before constructing an API handler and preserves the record model' do
        expect(AiWorkMetadata::Lib::Gemini::GenerateHandler).not_to receive(:new)

        expect(result.success?).to be_falsey
        expect(result.full_errors.message).to eq('AI Draft Metadata generation only supports Gemini models')
        expect(ai_work_metadata.reload.model).to eq(model)
        expect(ai_work_metadata.metadata_json).to be_nil
      end
    end
  end

  context 'when the response is not valid JSON' do
    let(:response_json) { 'not json at all' }

    it 'fails and stores the reasoning/metadata but not metadata_json' do
      expect(result.success?).to be_falsey
      expect(result.full_errors.message).to include('AI work metadata JSON validation failed')

      ai_work_metadata.reload
      expect(ai_work_metadata.metadata_json).to be_nil
      expect(ai_work_metadata.reasoning).to eq('because reasons')
    end
  end

  context 'when a response served partly from a context cache fails validation' do
    let(:handler_response) { ['not json at all', '', { 'total_token_count' => 42, 'cached_content_token_count' => 30 }, nil] }

    it 'still records the cached token count' do
      expect(result.success?).to be_falsey
      expect(ai_work_metadata.reload.metadata).to include('total_token_count' => 42, 'cached_token_count' => 30)
    end
  end

  context 'when the response is missing an expected field' do
    let(:response_json) { {}.to_json }

    it 'fails validation' do
      expect(result.success?).to be_falsey
      expect(result.full_errors.message).to include('Missing fields')
    end
  end

  context 'when the collection has a subject heading field with an authority list' do
    let!(:subject_field) do
      create(:transcription_field, :as_metadata, label: 'Subject', input_type: 'subject_headings',
                                                 collection: collection, position: 2, line_number: 2)
    end
    let!(:inventory) { subject_field.create_subject_heading_inventory!(filename: 'headings.csv', row_count: 1, source_rows: []) }
    let(:candidates) { [{ 'heading' => 'Murder', 'uri' => 'http://id.loc.gov/authorities/subjects/sh85088613' }] }

    before do
      allow_any_instance_of(AiWorkMetadata::Lib::SubjectHeadingGenerator).to receive(:perform)
        .and_return([candidates, 'heading reasons', { total_token_count: 900, model: 'gemini-3.6-flash' }])
    end

    it 'stores subject heading candidates by field alongside the regular metadata' do
      expect(result.success?).to be_truthy
      ai_work_metadata.reload
      expect(ai_work_metadata.metadata_json).to eq({ text_field.id.to_s => 'A great title' })
      expect(ai_work_metadata.subject_heading_candidates).to eq({ subject_field.id.to_s => candidates })
      expect(ai_work_metadata.reasoning).to eq("because reasons\n\nheading reasons")
      expect(ai_work_metadata.metadata['total_token_count']).to eq(942)
      expect(ai_work_metadata.metadata['subject_headings']).to eq({ subject_field.id.to_s => { 'total_token_count' => 900, 'model' => 'gemini-3.6-flash' } })
    end

    it 'passes the run to the subject heading generator so the run can share a context cache' do
      run = AiWorkMetadataRun.create!(collection: collection, kind: 'all')
      ai_work_metadata.update!(ai_work_metadata_run: run)
      allow(AiWorkMetadata::Lib::SubjectHeadingGenerator).to receive(:new).and_call_original

      expect(result.success?).to be_truthy
      expect(AiWorkMetadata::Lib::SubjectHeadingGenerator).to have_received(:new).with(hash_including(run: run))
    end

    it 'totals the input tokens served from a context cache' do
      allow_any_instance_of(AiWorkMetadata::Lib::SubjectHeadingGenerator).to receive(:perform)
        .and_return([candidates, '', { total_token_count: 900, cached_content_token_count: 800 }])

      expect(result.success?).to be_truthy
      expect(ai_work_metadata.reload.metadata['cached_token_count']).to eq(800)
    end

    it 'adds the main call to the cached token count' do
      allow_any_instance_of(AiWorkMetadata::Lib::Gemini::GenerateHandler).to receive(:perform)
        .and_return([response_json, '', { 'total_token_count' => 42, 'cached_content_token_count' => 30 }, nil])
      allow_any_instance_of(AiWorkMetadata::Lib::SubjectHeadingGenerator).to receive(:perform)
        .and_return([candidates, '', { total_token_count: 900, cached_content_token_count: 800 }])

      expect(result.success?).to be_truthy
      expect(ai_work_metadata.reload.metadata['cached_token_count']).to eq(830)
    end

    it 'leaves out the cached token count when nothing was cached' do
      expect(result.success?).to be_truthy
      expect(ai_work_metadata.reload.metadata).not_to have_key('cached_token_count')
    end

    context 'and no other metadata fields' do
      before { text_field.destroy }

      it 'only generates subject headings' do
        expect_any_instance_of(AiWorkMetadata::Lib::Gemini::GenerateHandler).not_to receive(:perform)

        expect(result.success?).to be_truthy
        ai_work_metadata.reload
        expect(ai_work_metadata.metadata_json).to be_nil
        expect(ai_work_metadata.subject_heading_candidates).to eq({ subject_field.id.to_s => candidates })
        expect(ai_work_metadata.metadata['total_token_count']).to eq(900)
      end
    end

    context 'when the subject heading field has no authority list yet' do
      before { inventory.destroy }

      it 'skips subject headings' do
        expect_any_instance_of(AiWorkMetadata::Lib::SubjectHeadingGenerator).not_to receive(:perform)

        expect(result.success?).to be_truthy
        expect(ai_work_metadata.reload.subject_heading_candidates).to be_nil
      end
    end
  end

  context 'when the draft belongs to a split (#6161)' do
    let(:run) { collection.ai_work_metadata_runs.create!(kind: 'split', user: owner) }
    let(:response_json) { { text_field.id.to_s => 'A great title', 'suggested_title' => suggestion }.to_json }
    let(:suggestion) { '  Letter, Ellen Austin   to Charles W. Austin ' }

    before { ai_work_metadata.update!(ai_work_metadata_run: run) }

    it 'keeps the suggested title apart from the field values' do
      expect(result).to be_success
      ai_work_metadata.reload
      expect(ai_work_metadata.metadata_json).to eq({ text_field.id.to_s => 'A great title' })
      expect(ai_work_metadata.suggested_title).to eq('Letter, Ellen Austin to Charles W. Austin')
      expect(ai_work_metadata.metadata['total_token_count']).to eq(42)
    end

    context 'and the suggestion is the work\'s own title' do
      let(:suggestion) { work.title }

      it 'keeps no suggestion' do
        result
        expect(ai_work_metadata.reload.suggested_title).to be_nil
      end
    end

    context 'and there is no suggestion' do
      let(:suggestion) { nil }

      it 'keeps no suggestion' do
        result
        expect(ai_work_metadata.reload.suggested_title).to be_nil
      end
    end
  end

  it 'drops a suggested title outside a split' do
    allow_any_instance_of(AiWorkMetadata::Lib::Gemini::GenerateHandler).to receive(:perform)
      .and_return([{ text_field.id.to_s => 'A great title', 'suggested_title' => 'Other' }.to_json, '', { 'total_token_count' => 1 }, nil])
    result
    expect(ai_work_metadata.reload.metadata_json).to eq({ text_field.id.to_s => 'A great title' })
    expect(ai_work_metadata.suggested_title).to be_nil
  end
end
