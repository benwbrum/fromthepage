require 'spec_helper'

describe AiTranscription::Create do
  let!(:owner) { create(:unique_user, :owner) }
  let!(:collection) { create(:collection, owner_user_id: owner.id) }
  let!(:work) { create(:work, collection: collection) }
  let!(:page) { create(:page, :with_image, work: work) }

  let(:user) { owner }
  let(:model) { nil }
  let(:prompt_file) { nil }
  let(:retranscribe) { false }

  let(:prompt) { File.read(Rails.root.join('lib/transcription_prompt.txt')) }

  let(:result) do
    described_class.new(
      page: page,
      user: user,
      model: model,
      prompt_file: prompt_file,
      retranscribe: retranscribe
    ).call
  end

  before do
    Current.user = user
  end

  it 'initializes processing ai_transcription record' do
    expect(result.success?).to be_truthy
    expect(result.ai_transcription).to have_attributes(
      page_id: page.id,
      model: AiTranscription::DEFAULT_MODEL,
      prompt: prompt,
      status: 'processing'
    )
  end

  it 'instructs the transcriber to preserve multiline cells within one Markdown row' do
    expect(result.ai_transcription.prompt).to include(
      'Use <lb/> for line breaks within a cell',
      'Jan 1 | Payment for flour<lb/>and provisions | 5.00'
    )
  end

  context 'when user is admin' do
    let!(:user) { create(:unique_user, :admin) }

    it 'initializes processing ai_transcription record' do
      expect(result.success?).to be_truthy
      expect(result.ai_transcription).to have_attributes(
        page_id: page.id,
        model: AiTranscription::DEFAULT_MODEL,
        prompt: prompt,
        status: 'processing'
      )
    end
  end

  context 'when custom model' do
    let(:model) { 'gemini-1.5.pro' }

    it 'initializes processing ai_transcription record' do
      expect(result.success?).to be_truthy
      expect(result.ai_transcription).to have_attributes(
        page_id: page.id,
        model: model,
        prompt: prompt,
        status: 'processing'
      )
    end
  end

  context 'when custom prompt exists' do
    let(:prompt_file) { 'test_data/ai_transcriptions/custom_prompt.txt' }
    let(:prompt) { File.read(Rails.root.join(prompt_file)) }

    it 'initializes processing ai_transcription record' do
      expect(result.success?).to be_truthy
      expect(result.ai_transcription).to have_attributes(
        page_id: page.id,
        model: AiTranscription::DEFAULT_MODEL,
        prompt: prompt,
        status: 'processing'
      )
      expect(prompt).to eq("This is a custom prompt\n")
    end
  end

  context 'when custom prompt does not exist' do
    let(:prompt_file) { 'test_data/ai_transcription/missing_prompt.txt' }
    let(:prompt) do
      'Please transcribe all the text you see in this image. ' \
      'Preserve the original formatting, line breaks, and layout as much as possible. ' \
      'If the text is handwritten, do your best to interpret it accurately. ' \
      'Do not add any commentary or explanations - only provide the transcribed text.'
    end

    it 'initializes processing ai_transcription record' do
      expect(result.success?).to be_truthy
      expect(result.ai_transcription).to have_attributes(
        page_id: page.id,
        model: AiTranscription::DEFAULT_MODEL,
        prompt: prompt,
        status: 'processing'
      )
    end
  end

  context 'when ai_transcription for page exist' do
    context 'when status is new' do
      let!(:ai_transcription) { create(:ai_transcription, page_id: page.id, source_text: nil, status: :new) }

      it 'updates processing ai_transcription record' do
        expect(result.success?).to be_truthy
        expect(result.ai_transcription).to have_attributes(
          id: ai_transcription.id,
          page_id: page.id,
          model: AiTranscription::DEFAULT_MODEL,
          prompt: prompt,
          status: 'processing'
        )
      end
    end

    context 'when status is error' do
      let!(:ai_transcription) { create(:ai_transcription, page_id: page.id, source_text: nil, status: :error) }

      it 'updates processing ai_transcription record' do
        expect(result.success?).to be_truthy
        expect(result.ai_transcription).to have_attributes(
          id: ai_transcription.id,
          page_id: page.id,
          model: AiTranscription::DEFAULT_MODEL,
          prompt: prompt,
          status: 'processing'
        )
      end
    end

    context 'when status is processing' do
      let!(:ai_transcription) { create(:ai_transcription, page_id: page.id, source_text: nil, status: :processing) }

      it 'blocks user from creating ai_transcription' do
        expect(result.success?).to be_falsey
        expect(result.full_errors.message).to eq('AI Transcription generation is either in progress or completed!')
      end

      context 'when retranscribe is true' do
        let(:retranscribe) { true }

        it 'creates new processing ai_transcription record' do
          expect(result.success?).to be_truthy
          expect(result.ai_transcription).to have_attributes(
            page_id: page.id,
            model: AiTranscription::DEFAULT_MODEL,
            prompt: prompt,
            status: 'processing'
          )
          expect(result.ai_transcription.id).not_to eq(ai_transcription.id)
        end
      end
    end

    context 'when status is finished' do
      let!(:ai_transcription) { create(:ai_transcription, page_id: page.id, source_text: nil, status: :finished) }

      it 'blocks user from creating ai_transcription' do
        expect(result.success?).to be_falsey
        expect(result.full_errors.message).to eq('AI Transcription generation is either in progress or completed!')
      end

      context 'when retranscribe is true' do
        let(:retranscribe) { true }

        it 'creates new processing ai_transcription record' do
          expect(result.success?).to be_truthy
          expect(result.ai_transcription).to have_attributes(
            page_id: page.id,
            model: AiTranscription::DEFAULT_MODEL,
            prompt: prompt,
            status: 'processing'
          )
          expect(result.ai_transcription.id).not_to eq(ai_transcription.id)
        end
      end
    end

    context 'when latest finished ai_transcription is from another engine' do
      let(:model) { 'claude-sonnet-4-6' }
      let!(:ai_transcription) do
        create(:ai_transcription, page_id: page.id, model: 'gemini-3-pro-preview', source_text: nil, status: :finished)
      end

      it 'creates a new processing ai_transcription record without retranscribe mode' do
        expect(result.success?).to be_truthy
        expect(result.ai_transcription).to have_attributes(
          page_id: page.id,
          model: model,
          prompt: prompt,
          status: 'processing'
        )
        expect(result.ai_transcription.id).not_to eq(ai_transcription.id)
      end
    end

    context 'when an older finished ai_transcription is from the same engine' do
      let(:model) { 'claude-sonnet-4-6' }
      let!(:same_engine_ai_transcription) do
        create(:ai_transcription, page_id: page.id, model: 'claude-opus-4-6',
                                  source_text: nil, status: :finished, created_at: 2.days.ago)
      end
      let!(:different_engine_ai_transcription) do
        create(:ai_transcription, page_id: page.id, model: 'gemini-3-pro-preview',
                                  source_text: nil, status: :finished, created_at: 1.day.ago)
      end

      it 'blocks user from creating a duplicate transcription for that engine' do
        expect(result.success?).to be_falsey
        expect(result.full_errors.message).to eq('AI Transcription generation is either in progress or completed!')
      end
    end
  end

  context 'when collection is field_based' do
    let!(:collection) { create(:collection, :field_based, owner_user_id: owner.id) }
    let!(:work)       { create(:work, collection: collection) }
    let!(:page)       { create(:page, :with_image, work: work) }
    let!(:text_field) do
      create(:transcription_field, :text_field,
             label: 'Name', collection: collection, position: 1, line_number: 1)
    end
    let!(:select_field) do
      create(:transcription_field, :select_field,
             label: 'County', options: 'Beaver;Box Elder',
             collection: collection, position: 2, line_number: 2)
    end

    it 'builds a field-based prompt instead of the default file prompt' do
      expect(result.success?).to be_truthy
      prompt = result.ai_transcription.prompt
      expect(prompt).to include(text_field.id.to_s)
      expect(prompt).to include('Name')
      expect(prompt).to include(select_field.id.to_s)
      expect(prompt).to include('County')
    end

    it 'does not use the default text transcription prompt' do
      default_prompt_fragment = 'Preserve the original formatting'
      expect(result.ai_transcription.prompt).not_to include(default_prompt_fragment)
    end

    it 'sets status to processing' do
      expect(result.ai_transcription.status).to eq('processing')
    end

    context 'when a custom prompt_file is supplied' do
      let(:prompt_file) { 'test_data/ai_transcriptions/custom_prompt.txt' }

      it 'uses the custom file prompt instead of the field-based prompt' do
        expect(result.success?).to be_truthy
        expect(result.ai_transcription.prompt).to eq("This is a custom prompt\n")
        expect(result.ai_transcription.prompt).not_to include(text_field.id.to_s)
      end
    end
  end

  context 'when user has no permission' do
    let!(:user) { create(:unique_user) }
    let!(:collection) { create(:collection, owner_user_id: owner.id, visibility: :private, blocked_users: [user]) }

    it 'blocks user from creating ai_transcription' do
      expect(result.success?).to be_falsey
      expect(result.full_errors.message).to eq('User has no permission to create AiTranscription on this page')
    end
  end
end
