class TranscribeController  < ApplicationController
  include AbstractXmlController
  include DisplayHelper
  include EdgeCacheable

  require 'rexml/document'
  include Magick
  before_action :authorized?, except: [:zoom, :guest, :help, :still_editing, :active_editing]
  before_action :active?, except: [:still_editing, :active_editing]

  prepend_before_action :require_save_session, only: [:save_transcription, :save_translation]
  # The default strategy is null_session, which can clear an already-authorized
  # user's session and then continue into the save action with no current_user.
  protect_from_forgery with: :exception, prepend: true, except: [:zoom, :unzoom]
  prepend_around_action :recover_interrupted_save, only: [:save_transcription, :save_translation]
  prepend_before_action only: :still_editing do
    # The editor's timer checks whether the session is active without extending it.
    request.env['devise.skip_trackable'] = true
  end
  # this prevents failed redirects after sign up
  skip_before_action :store_current_location
  skip_before_action :load_objects_from_params, only: :still_editing
  skip_before_action :load_html_blocks, only: [:still_editing, :active_editing]
  skip_around_action :switch_locale, only: [:still_editing, :active_editing]

  def display_page
    @ai_draft_used = false
    return if params[:recovery_id] && !restore_recovered_draft

    rollback_article_categories(params[:rollback_delete_ids], params[:rollback_unset_ids])

    handle_display_page_data
  end

  def monitor_view
    @is_monitor_view = true
    @collection = page.collection unless @collection
  end

  def guest
    if user_signed_in?
      redirect_to collection_transcribe_page_path(@collection.owner, @collection, @work, @page)
      return
    end

    return if @collection.visibility_public?

    redirect_to collection_display_page_path(@collection.owner, @collection, @work, @page)
  end

  def mark_page_blank
    @result = Transcribe::MarkAsBlank.new(
      page: @page,
      user: current_user
    ).call

    @page = @result.page

    respond_to(&:turbo_stream)
  end

  def save_transcription
    old_link_count = @page.page_article_links.where(text_type: 'transcription').count
    old_article_ids = @page.articles.pluck(:id)

    @quality_sampling = QualitySampling.find(params[:quality_sampling_id]) if params[:quality_sampling_id].present?

    @layout_mode = cookies[:transcribe_layout_mode] || @collection.default_orientation
    @ai_draft_used = ActiveModel::Type::Boolean.new.cast(params[:ai_draft_used])
    @page.attributes = page_params unless page_params.empty?

    if @page.field_based
      @field_cells = request.params[:fields]
      @page = TranscriptionField::Lib::Utils.parse_fields(page: @page, field_cells: @field_cells)
    end
    @page.ai_draft_used = @ai_draft_used

    unless params[:page]['needs_review'] == '1'
      @page = Transcribe::Lib::MarkAsBlankHandler.new(
        page: @page,
        page_params: mark_page_blank_params,
        user: current_user
      ).perform

      if params[:page]['mark_blank'] == '1' || @page.saved_change_to_status?
        next_page_id, flash_msg = next_lower_page_and_flash(@page, [:transcribe, :mark_page_blank])

        flash[:notice] = flash_msg
        redirect_to collection_transcribe_page_path(@collection.owner, @collection, @page.work, next_page_id)
        return
      end
    end

    @page = Transcribe::Lib::NeedsReviewHandler.new(
      page: @page,
      page_params: needs_review_params,
      user: current_user,
      save_to_needs_review: !params[:save_to_needs_review].nil?
    ).perform

    if params['save'] || save_to_incomplete || save_to_needs_review || save_to_transcribed || approve_to_transcribed
      message = log_transcript_attempt
      # leave the status alone if it's needs review, but otherwise set it to transcribed
      if save_to_incomplete && params[:page]['needs_review'] != '1'
        @page.status = :incomplete
      elsif save_to_needs_review && @page.work.collection.review_workflow
        @page.status = :needs_review
      elsif save_to_needs_review
        if params[:page]['needs_review'] != '1' && Page::COMPLETED_STATUSES.include?(@page.status)
          skip_re_review = @collection.owner == current_user ||
                           @collection.reviewers.ids.include?(current_user.id) ||
                           Deed.where(deed_type: DeedType::COMPLETED_TYPES, user_id: current_user.id, page_id: @page.id).any?

          @page.status = skip_re_review ? :transcribed : :needs_review
        else
          @page.status = params[:page]['needs_review'] == '1' ? :needs_review : :transcribed
        end
      elsif (save_to_transcribed && params[:page]['needs_review'] != '1') || approve_to_transcribed
        @page.status = :transcribed
      else
        # old code; possibly dead
        @page.status = :transcribed unless @page.status_needs_review?
      end

      if @page.save
        discard_recovered_draft
        # TODO: Implement in save_transcription refactor PR as well
        if @page.ai_draft_used
          record_deed(DeedType::AI_DRAFT)

          Transcribe::FlagAiUseJob.perform_later(
            page_id: @page.id,
            user_id: current_user.id
          )
        end

        log_transcript_success
        flash[:notice] = t('.saved_notice')

        # TODO: Implement in save_transcription refactor PR as well
        if @page.source_text_previously_changed?
          @page.ai_transcriptions.update_all(
            verbatim_cer: nil,
            verbatim_cer_distance: nil,
            verbatim_cer_length: nil,
            verbatim_wer: nil,
            verbatim_wer_distance: nil,
            verbatim_wer_length: nil,
            verbatim_non_stopword_accuracy: nil,
            text_cer: nil,
            text_cer_distance: nil,
            text_cer_length: nil,
            text_wer: nil,
            text_wer_distance: nil,
            text_wer_length: nil
          )

          Transcribe::CalculateAiStatsJob.perform_later(
            page_id: @page.id,
            user_id: current_user.id
          )
        end

        if @page.work.ocr_correction
          record_deed(DeedType::OCR_CORRECTED)
        elsif @page.source_text_previously_changed?
          record_transcription_deed
        end

        # don't reset subjects if they're disabled
        unless @page.collection.subjects_disabled || (@page.source_text.include?('[[') == false)
          # use the new links to blank the graphs
          @page.clear_article_graphs

          new_link_count = @page.page_article_links.where(text_type: 'transcription').count

          record_deed(DeedType::PAGE_INDEXED) if old_link_count.zero? && new_link_count.positive?

          if new_link_count.positive? &&
             !@page.status_needs_review? &&
             !@page.status_incomplete?

            @page.update_columns(status: Page.statuses[:indexed])
          end
        end

        @work.work_statistic&.recalculate({ type: @page.status })
        @page.submit_background_processes('transcription')

        # if this is a guest user, force them to sign up after three saves
        if current_user.guest?
          deeds = Deed.where(user_id: current_user.id).where(deed_type: DeedType.edited_and_transcribed_pages).count
          if deeds < GUEST_DEED_COUNT
            flash[:notice] = t('.you_may_save_notice', guest_deed_count: GUEST_DEED_COUNT)
          else
            session[:user_return_to] = collection_transcribe_page_path(
              @collection.owner, @collection, @work, @page.id
            )
            redirect_to new_user_registration_path, resource: current_user
            return
          end
        end

        if params[:flow] == 'one-off' && !@page.status_needs_review?
          redirect_to collection_one_off_list_path(@collection.owner, @collection)
          return
        elsif params[:flow] =~ /user-contributions/ && !@page.status_needs_review?
          user_slug = params[:flow].sub('user-contributions ', '')
          redirect_to collection_user_contribution_list_path(@collection.owner, @collection, user_slug)
          return
        elsif @quality_sampling
          next_page = @quality_sampling.next_unsampled_page
          if next_page
            flash[:notice] = t('.saved_and_next_notice') if next_page.id != @page.id
            redirect_to collection_sampling_review_page_path(@collection.owner,
                                                             @collection, @quality_sampling,
                                                             next_page.id, flow: 'quality-sampling')
            return
          else
            redirect_to collection_quality_sampling_path(@collection.owner, @collection, @quality_sampling)
            return
          end
        else
          save_button_clicked = params[:save_to_incomplete] || params[:save_to_needs_review] ||
                                params[:save_to_transcribed]

          next_page_id = @page.last? || save_button_clicked ? @page.id : @page.lower_item.id
          flash[:notice] = t('.saved_and_next_notice') if next_page_id != @page.id

          cache_key = [
            'assign_categories',
            'save_transcription',
            current_user.id,
            @page.id,
            SecureRandom.hex(8)
          ].join(':')

          Rails.cache.write(
            cache_key,
            old_article_ids,
            expires_in: 30.minutes
          )

          redirect_to action: 'assign_categories', page_id: @page.id,
                      collection_id: @collection, next_page_id: next_page_id, article_ids_cache_key: cache_key
          return
        end
      else
        log_transcript_error(message)
      end
    elsif params['preview']
      @display_context = 'preview'
      @preview_xml = @page.wiki_to_xml(@page, Page::TEXT_TYPE::TRANSCRIPTION, true)

      handle_display_page_data
    elsif params['edit']
      handle_display_page_data
    elsif params['autolink']
      autolinked_source_text = autolink(@page.source_text)
      if Page.find(@page.id).source_text != autolinked_source_text
        @page.source_text = autolinked_source_text
        @autolinked_changed = true
      end
      handle_display_page_data
    end

    render action: 'display_page'
  rescue REXML::ParseException, StandardError => e
    return render_save_session_recovery(:unauthorized, :missing_user, error: e) unless current_user

    if params['save'] || save_to_incomplete || save_to_needs_review || save_to_transcribed || approve_to_transcribed
      log_transcript_exception(e, message)
    end

    if e.is_a?(REXML::ParseException)
      show_markup_error(@page.source_text, e)
    else # :nocov:
      flash[:error] = e.message
    end # :nocov:

    logger.fatal "\n\n#{e.class} (#{e.message}):\n"

    handle_transcription_json_data
    render action: 'display_page', status: :unprocessable_entity
    flash.clear
  end

  def assign_categories
    @text_type = params[:text_type]
    @next_page_id = params[:next_page_id] || @page.id

    # no reason to check articles if subjects disabled
    unless @page.collection.subjects_disabled
      @unassigned_articles = []
      old_article_ids = Rails.cache.read(params[:article_ids_cache_key]) || []
      @new_article_ids = @page.articles.where.not(id: old_article_ids).pluck(:id)

      # Separate translationa and transcription links
      left, right = @page.page_article_links.partition { |x| x.text_type == 'translation' }

      unassigned_links = (@text_type == 'translation' ? left : right).select { |link| link.article.categories.empty? }

      unless unassigned_links.empty?
        @unassigned_articles = unassigned_links.map(&:article).uniq
        render action: 'assign_categories'
        return
      end
    end

    # no uncategorized articles found, skip to display
    if @text_type == 'translation'
      redirect_to collection_translate_page_path(@collection.owner, @collection, @work, @next_page_id)
    else
      redirect_to collection_transcribe_page_path(@collection.owner, @collection, @work, @next_page_id)
    end
  end

  def translate
    return if params[:recovery_id] && !restore_recovered_draft

    handle_translate_data
  end

  def help
    @controller_path = 'help'
    edge_cache_public
  end

  def save_translation
    old_link_count = @page.page_article_links.where(text_type: 'translation').count
    old_article_ids = @page.articles.pluck(:id)

    @page.attributes = page_params

    unless params[:page]['needs_review'] == '1'
      @page = Transcribe::Lib::MarkAsBlankHandler.new(
        page: @page,
        page_params: mark_page_blank_params,
        user: current_user
      ).perform

      if params[:page]['mark_blank'] == '1' || @page.saved_change_to_translation_status?
        flash[:notice] = t('transcribe.mark_page_blank.saved_notice')
        redirect_to collection_display_page_path(@collection.owner, @collection, @page.work, @page.id)
        return
      end
    end

    @page = Transcribe::Lib::NeedsReviewHandler.new(
      page: @page,
      page_params: needs_review_params,
      user: current_user,
      type: :translation
    ).perform

    if params['save']
      message = log_translation_attempt
      # leave the status alone if it's needs review, but otherwise set it to translated
      @page.translation_status = :translated unless @page.translation_status_needs_review?

      if @page.save
        log_translation_success
        discard_recovered_draft
        record_translation_deed

        unless @page.collection.subjects_disabled || (@page.source_translation.include?('[[') == false)
          new_link_count = @page.page_article_links.where(text_type: 'translation').count
          logger.debug("DEBUG old_link_count=#{old_link_count}, new_link_count=#{new_link_count}")
          if old_link_count == 0 && new_link_count > 0
            record_deed(DeedType::TRANSLATION_INDEXED)
          end
          if new_link_count > 0 && !@page.translation_status_needs_review?
            @page.update_columns(translation_status: Page.translation_statuses[:indexed])
          end
        end

        @work.work_statistic.recalculate({ type: @page.translation_status }) if @work.work_statistic
        @page.submit_background_processes('translation')

        # if this is a guest user, force them to sign up after three saves
        if current_user.guest?
          deeds = Deed.where(user_id: current_user.id).where(deed_type: DeedType.edited_and_transcribed_pages).count
          if deeds < GUEST_DEED_COUNT
            flash[:notice] = t('.notice', guest_deed_count: GUEST_DEED_COUNT)
          else
            session[:user_return_to]=collection_translate_page_path(@collection.owner, @collection, @work, @page.id)
            redirect_to new_user_registration_path, resource: current_user
            return
          end
        end

        cache_key = [
          'assign_categories',
          'save_translation',
          current_user.id,
          @page.id,
          SecureRandom.hex(8)
        ].join(':')

        Rails.cache.write(
          cache_key,
          old_article_ids,
          expires_in: 30.minutes
        )

        redirect_to action: 'assign_categories', page_id: @page.id,
                    collection_id: @collection, text_type: 'translation', article_ids_cache_key: cache_key
        return
      else
        log_translation_error(message)
      end
    elsif params['preview']
      @display_context = 'preview'
      @preview_xml = @page.wiki_to_xml(@page, Page::TEXT_TYPE::TRANSLATION, true)

      handle_translate_data
    elsif params['edit']
      handle_translate_data
    elsif params['autolink']
      @page.source_translation = autolink(@page.source_translation)

      handle_translate_data
    end

    render action: 'translate'
  rescue REXML::ParseException, StandardError => e
    return render_save_session_recovery(:unauthorized, :missing_user, error: e) unless current_user

    if params['save']
      log_translation_exception(e, message)
    end

    if e.is_a?(REXML::ParseException)
      show_markup_error(@page.source_translation, e)
    else # :nocov:
      flash[:error] = e.message
    end # :nocov:

    logger.fatal "\n\n#{e.class} (#{e.message}):\n"

    render action: 'translate', status: :unprocessable_entity
    flash.clear
  end

  def still_editing
    if current_user
      @page = Page.find(params[:page_id])
      @page.update_columns(edit_started_at: Time.now, edit_started_by_user_id: current_user.id)
      render plain: ''
    else
      render plain: 'session expired', status: 401
    end
  end

  # only exists for ahoy time tracking
  def active_editing
    if current_user
      render plain: ''
    else
      render plain: 'session expired', status: 401
    end
  end

  def goto_next_untranscribed_page
    next_page_path = user_profile_path(@work.collection.owner)
    flash[:notice] = t('.notice')

    if @work.next_untranscribed_page
      flash[:notice] = t('.another_page_notice')
      next_page_path = collection_transcribe_page_path(@work.collection.owner, @work.collection, @work, @work.next_untranscribed_page)
    elsif @collection.class == DocumentSet
      docset = @collection
      next_page = docset.find_next_untranscribed_page_for_user(current_user)
      if !next_page.nil?
        flash[:notice] = t('.no_more_pages_notice')
        next_page_path = collection_transcribe_page_path(docset.owner, docset, next_page.work, next_page)
      else # Docset has no more Untranscribed works, bump up to collection level
        next_page = docset.collection.find_next_untranscribed_page_for_user(current_user)
        unless next_page.nil?
          flash[:notice] = t('.no_more_pages_notice')
          next_page_path = collection_transcribe_page_path(docset.collection.owner, docset.collection, next_page.work, next_page)
        end
      end
    else
      next_page = @collection.find_next_untranscribed_page_for_user(current_user)
      unless next_page.nil?
        flash[:notice] = t('.no_more_pages_notice')
        next_page_path = collection_transcribe_page_path(@collection.owner, @collection, next_page.work, next_page)
      end
    end
    redirect_to next_page_path
  end

  protected

  def show_markup_error(source, error)
    hint = Transcribe::Lib::MarkupError.new(source, error)
    @markup_error_tag = hint.tag
    flash.now[:error] = ERB::Util.html_escape(hint.message)
  end

  TRANSLATION='TRANSLATION'
  TRANSCRIPTION='TRANSCRIPTION'

  def log_attempt(attempt_type, source_text)
    # we have access to @page, @user, and params
    @transcript_date = Time.now
    log_message = "#{attempt_type}\t#{@transcript_date}\n"
    user = current_user
    log_message << "#{attempt_type}\tUser\tID: #{user&.id}\tEmail: #{user&.email}\tDisplay Name: #{user&.display_name}\n"
    log_message << "#{attempt_type}\tCollection\tID: #{@collection.id}\tTitle:#{@collection.title}\tOwner Email: #{@collection.owner.email}\n"
    log_message << "#{attempt_type}\tWork\tID: #{@work.id}\tTitle: #{@work.title}\n"
    log_message << "#{attempt_type}\tPage\tID: #{@page.id}\tPosition: #{@page.position}\tTitle:#{@page.title}\n"
    log_message << "#{attempt_type}\tSource Text:\nBEGIN_SOURCE_TEXT\n#{source_text}\nEND_SOURCE_TEXT\n\n"

    logger.info("#{attempt_type} request_id=#{request.request_id} user_id=#{user&.id} page_id=#{@page.id} attempt")
    log_message
  end

  def log_exception(attempt_type, ex, message)
    log_message = "#{attempt_type}\t#{@transcript_date}\tERROR\tEXCEPTION\t"
    logger.error(log_message + ex.message)
    logger.error(ex.backtrace.join("\n"))
    log_email_error(message, ex)
  end

  def log_error(attempt_type, message)
    log_message = "#{attempt_type}\t#{@transcript_date}\tERROR\t"
    logger.info(@page.errors[:base].join("\t#{log_message}"))
    log_email_error(message, @page.errors[:base])
  end

  def log_success(attempt_type)
    log_message = "#{attempt_type}\t#{@transcript_date}\tSUCCESS\t"
    logger.info(log_message)
  end


  def log_transcript_attempt
    # we have access to @page, @user, and params
    if @page.field_based
      if request.params[:fields].nil?
        source_text = '[NULL FIELD-BASED PARAMS]'
      else
        source_text = request.params[:fields].pretty_inspect
      end
    else
      source_text = params[:page][:source_text]
    end

    log_message = log_attempt(TRANSCRIPTION, source_text)
    log_message
  end

  def log_transcript_exception(ex, message)
    log_exception(TRANSCRIPTION, ex, message)
  end

  def log_transcript_error(message)
    log_error(TRANSCRIPTION, message)
  end

  def log_transcript_success
    log_success(TRANSCRIPTION)
  end

  def log_translation_attempt
    # we have access to @page, @user, and params
    log_message = log_attempt(TRANSLATION, params[:page][:source_translation])
    log_message
  end

  def log_translation_exception(ex, message)
    log_exception(TRANSLATION, ex, message)
  end

  def log_translation_error(message)
    log_error(TRANSLATION, message)
  end

  def log_translation_success
    log_success(TRANSLATION)
  end

  def log_email_error(message, ex)
    if SMTP_ENABLED
      begin
        SystemMailer.page_save_failed(message, ex).deliver!
      rescue StandardError => e
        print "SMTP Failed: Exception: #{e.message}"
      end
    end
  end

  def record_transcription_deed
    deed = stub_deed

    if @page.deeds.where(deed_type: DeedType::PAGE_TRANSCRIPTION).any?
      deed.deed_type = DeedType::PAGE_EDIT
    else
      deed.deed_type = DeedType::PAGE_TRANSCRIPTION
    end

    deed.save!
    update_search_attempt_contributions
  end

  def stub_deed
    deed = Deed.new
    deed.note = @note
    deed.page = @page
    deed.work = @work
    if @collection.is_a?(Collection)
      deed.collection = @collection
    else
      deed.collection = @collection.collection
    end
    deed.user = current_user

    deed
  end

  def record_deed(type)
    deed = stub_deed
    deed.deed_type = type
    deed.save!
    update_search_attempt_contributions
  end

  def record_translation_deed
    deed = stub_deed
    if @page.page_versions.size < 2 || @page.page_versions.second.source_translation.blank?
      deed.deed_type = DeedType::PAGE_TRANSLATED
    else
      deed.deed_type = DeedType::PAGE_TRANSLATION_EDIT
    end
    deed.save!
    update_search_attempt_contributions
  end

  private

  def require_save_session
    render_save_session_recovery(:unauthorized, :missing_user) unless current_user
  end

  def recover_interrupted_save
    failure = catch(:warden) do
      begin
        yield
      rescue ActionController::InvalidAuthenticityToken => exception
        recover_unverified_save(exception)
      end
      return
    end
    throw :warden, failure unless failure[:message] == :timeout

    recover_submitted_draft
    render_save_session_recovery(:unprocessable_entity, :timeout)
  end

  def recover_unverified_save(exception)
    recover_submitted_draft
    if current_user && @resume_recovery_id
      no_store_recovery_response
      return redirect_to @recovery_editor_path, status: :see_other
    end

    render_save_session_recovery(:unprocessable_entity, :invalid_csrf, error: exception)
  end

  def recover_submitted_draft
    context = Transcribe::Lib::DraftRecovery.verify_form(params[:save_recovery_token], page_id: params[:page_id], mode: recovery_mode)
    return unless context
    return if current_user && (context['user_id'] != current_user.id || !recovery_context(context))

    draft = { 'context' => context, 'page' => recovery_page_attributes,
              'fields' => params[:fields].is_a?(ActionController::Parameters) ? params[:fields].to_unsafe_h : nil,
              'ai_draft_used' => ActiveModel::Type::Boolean.new.cast(params[:ai_draft_used]) }
    @resume_recovery_id = Transcribe::Lib::DraftRecovery.store(draft)
    if @resume_recovery_id
      @recovery_editor_path = Transcribe::Lib::DraftRecovery.editor_path(context, @resume_recovery_id)
    end
  end

  def recovery_mode
    ['translate', 'save_translation'].include?(action_name) ? 'translation' : 'transcription'
  end

  def save_recovery_token
    Transcribe::Lib::DraftRecovery.form_token(user: current_user, page: @page, collection: @collection, mode: recovery_mode)
  end
  helper_method :save_recovery_token

  def recovery_page_attributes
    return {} unless params[:page].is_a?(ActionController::Parameters)

    params[:page].permit(:source_text, :source_translation, :title).to_h
  end

  def recovery_context(context)
    page = Page.find_by(id: context['page_id'])
    klass = { 'Collection' => Collection, 'DocumentSet' => DocumentSet }[context['collection_type']]
    collection = klass&.find_by(id: context['collection_id'])
    return unless page&.work && collection && collection.pages.exists?(page.id)
    return unless collection.active? && collection.show_to?(current_user) && current_user.can_transcribe?(page.work, collection)

    [page, collection]
  end

  def restore_recovered_draft
    no_store_recovery_response
    draft = Transcribe::Lib::DraftRecovery.fetch(params[:recovery_id])
    unless draft
      flash.now[:alert] = t('transcribe.save_session_recovery.unavailable')
      return true
    end
    context = draft['context']
    if context['user_id'] != current_user.id
      head :forbidden
      return false
    end
    unless context['page_id'] == @page.id && context['collection_id'] == @collection.id &&
           context['collection_type'] == @collection.class.name && context['mode'] == recovery_mode
      head :not_found
      return false
    end

    @page.assign_attributes(draft['page'])
    if draft['fields'].present?
      ids = @collection.transcription_fields.pluck(:id).map(&:to_s)
      raise ArgumentError, 'Unavailable draft fields' unless @page.field_based && (draft['fields'].keys - ids).empty?

      @page = TranscriptionField::Lib::Utils.parse_fields(page: @page, field_cells: draft['fields'])
    end
    @recovery_id = params[:recovery_id]
    @ai_draft_used = draft['ai_draft_used']
    flash.now[:alert] = t('transcribe.save_session_recovery.restored')
    true
  rescue JSON::ParserError, ArgumentError, TypeError, NoMethodError => e
    @submitted_text = draft['page'][recovery_mode == 'translation' ? 'source_translation' : 'source_text']
    @submitted_fields = JSON.pretty_generate(draft['fields']) if draft['fields']
    render_save_session_recovery(:unprocessable_entity, :unavailable_fields, error: e)
    false
  end

  def discard_recovered_draft
    draft = Transcribe::Lib::DraftRecovery.fetch(params[:recovery_id])
    return unless draft && draft['context']['user_id'] == current_user.id && draft['context']['page_id'] == @page.id

    Transcribe::Lib::DraftRecovery.delete(params[:recovery_id])
  end

  def no_store_recovery_response
    response.headers['Cache-Control'] = 'no-store'
    # Keep same-origin form Origins valid while hiding recovery URLs from other sites.
    response.headers['Referrer-Policy'] = 'same-origin'
    response.headers['X-Robots-Tag'] = 'noindex, nofollow, noarchive'
  end

  def render_save_session_recovery(status, reason, error: nil)
    # Do not load records or render the editor here: the session may be absent
    # and the normal editor requires an authorized user and collection context.
    submitted_page = params[:page]
    if submitted_page.is_a?(ActionController::Parameters)
      field = action_name == 'save_translation' ? :source_translation : :source_text
      @submitted_text ||= submitted_page[field].to_s
    end
    if params[:fields].is_a?(ActionController::Parameters)
      @submitted_fields = JSON.pretty_generate(params[:fields].to_unsafe_h)
    end
    if !@recovery_editor_path && params[:page_id].to_s.match?(/\A\d+\z/)
      if action_name == 'save_translation'
        @recovery_editor_path = transcribe_translate_path(page_id: params[:page_id])
      else
        @recovery_editor_path = transcribe_display_page_path(page_id: params[:page_id])
      end
    end

    no_store_recovery_response
    logger.warn("Save rejected request_id=#{request.request_id} reason=#{reason} error_class=#{error&.class}")
    # Only submitted content belongs on this screen, never unloaded/private
    # collection context left over from a failed action.
    @collection = @work = @page = @user = @document_set = @quality_sampling = nil
    flash.clear unless current_user
    switch_locale { render :save_session_recovery, layout: 'application', status: status }
  end

  def authorized?
    unless user_signed_in?
      redirect_to new_user_session_path

      return
    end

    return if current_user.can_transcribe?(@work, @collection)

    redirect_to collection_display_page_path(@collection.owner, @collection, @work, @page)
  end

  def active?
    return if @collection.active?

    # Redirect to collection overview instead of display page for inactive collections
    redirect_to collection_path(@collection.owner, @collection)
  end

  def rollback_article_categories(destroy_ids, unset_ids)
    Article.where(id: unset_ids).update(categories: []) if unset_ids

    if destroy_ids
      candidate_articles = Article.where(id: destroy_ids, provenance: nil)
      candidate_articles.each do |candidate|
        if candidate.pages.count == 1 # don't delete uncategorized subjects that appear elsewhere
          candidate.destroy!
        end
      end
    end
  end

  def handle_display_page_data
    @collection ||= page.collection
    @auto_fullscreen = cookies[:auto_fullscreen] || 'no'
    @layout_mode = cookies[:transcribe_layout_mode] || @collection.default_orientation
    session[:col_id] = @collection.slug
    @current_user_alerted = false
    @field_preview ||= {}
    unless params[:quality_sampling_id].blank?
      @quality_sampling = QualitySampling.find(params[:quality_sampling_id])
    end

    handle_transcription_json_data

    return if @page.edit_started_at.nil?

    cutoff_time = Time.now - 1.minute
    return unless @page.edit_started_by_user_id != current_user.id && @page.edit_started_at > cutoff_time

    flash.now[:info] = t('transcribe.display_page.alert')
    @current_user_alerted = true
  end

  def handle_transcription_json_data
    return unless @page.field_based

    if @page.transcription_json.nil?
      transcription_fields = @collection.transcription_fields
                                        .order(:line_number, :position)
      spreadsheet_columns_map = SpreadsheetColumn.where(transcription_field_id: transcription_fields.select(:id))
                                                 .order(:position).group_by(&:transcription_field_id)
      grouped_transcription_fields = transcription_fields.group_by(&:line_number)

      field_cells = TranscriptionField::Lib::Utils.table_cells_to_field_cells(
        page: @page,
        grouped_transcription_fields: grouped_transcription_fields,
        spreadsheet_columns_map: spreadsheet_columns_map
      )

      @page = TranscriptionField::Lib::Utils.parse_fields(page: @page, field_cells: field_cells)
    end

    @field_presenter = TranscriptionField::Lib::Presenter.new(
      view_context: view_context,
      collection: @collection,
      page: @page
    )
  end

  def handle_translate_data
    session[:col_id] = @collection.slug
    @controller_path = 'translate'
    @fromImage = cookies[:fromImage] || false
  end

  def page_params
    params.require(:page).permit(:source_text, :source_translation, :title)
  end

  def mark_page_blank_params
    params.require(:page).permit(:mark_blank)
  end

  def needs_review_params
    params.require(:page).permit(:needs_review)
  end

  # i18n-tasks-use t('transcribe.mark_page_blank.saved_notice')
  # i18n-tasks-use t('transcribe.mark_page_blank.saved_and_next_notice')
  def next_lower_page_and_flash(page, scope)
    next_page_id = page.last? ? page.id : page.lower_item.id
    flash_msg = page.id == next_page_id ? t('saved_notice', scope: scope) : t('saved_and_next_notice', scope: scope)

    [next_page_id, flash_msg]
  end

  def save_to_incomplete
    params[:save_to_incomplete] || params[:done_to_incomplete]
  end

  def save_to_needs_review
    params[:save_to_needs_review] || params[:done_to_needs_review]
  end

  def save_to_transcribed
    params[:save_to_transcribed] || params[:done_to_transcribed]
  end

  def approve_to_transcribed
    params[:approve_to_transcribed]
  end
end
