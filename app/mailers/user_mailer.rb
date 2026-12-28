require 'csv'

class UserMailer < ActionMailer::Base
  include Rails.application.routes.url_helpers
  default from: SENDING_EMAIL_ADDRESS
  layout 'mailer'

  before_action :add_inline_attachments!

  def subject_heading_validation_finished(validation, recipient: nil)
    @validation = validation
    @field = validation.transcription_field
    @collection = @field.collection
    @review_url = collection_subject_headings_validation_url(@collection.owner, @collection, @field)
    subject = validation.status == 'failed' ? 'Your subject heading validation failed' : 'Your subject heading validation is ready to review'
    mail to: (recipient || @collection.owner).email, subject: subject
  end

  # Subject can be set in your I18n file at config/locales/en.yml
  # with the following lookup:
  #
  #   en.user_mailer.upload_finished.subject
  #
  def upload_finished(document_upload)
    @document_upload = document_upload

    mail to: @document_upload.user.email, subject: 'Your upload is ready'
  end

  def upload_no_images_warning(document_upload)
    @document_upload = document_upload

    mail to: @document_upload.user.email, subject: 'Upload processing complete - no images found'
  end

  def segmentation_finished(user, work, collection)
    @user = user
    @work = work
    @collection = collection
    mail to: @user.email, subject: t('.subject', work: @work.title)
  end

  # A split run has its suggestions ready to review, or has failed (#6161). Sent later, so it is dropped if the run
  # has since moved on from that status (e.g. the owner discarded it) or lost its work or owner.
  def segmentation_run_finished(run, status)
    @run = run
    @work = run.work
    @user = run.user
    return if @work.nil? || @user.nil? || run.status != status

    @collection = @work.collection
    names = { work: @work.title, collection: @collection.title }
    if run.ready?
      @link_url = collection_work_segmentation_run_url(@collection.owner, @collection, @work)
      @link_text = t('.review')
      @heading = t('.ready_subject', work: @work.title)
      @body = t('.ready_body', count: run.items.count, **names)
    else
      @link_url = edit_collection_work_ai_transcriptions_url(@collection.owner, @collection, @work)
      @link_text = t('.view_settings')
      @heading = t('.failed_subject', work: @work.title)
      @body = t('.failed_body', **names)
    end
    mail to: @user.email, subject: @heading
  end

  def bulk_export_finished(bulk_export)
    @bulk_export = bulk_export

    mail to: @bulk_export.user.email, subject: 'Your export is ready'
  end

  def new_owner(user, text)
    @owner = user
    @text = text
    mail to: @owner.email, subject: 'New FromThePage Owner'
  end

  def added_note(user, note, collection = nil)
    @user = user
    @note = note
    @page = note.page
    @collection = collection || note.collection
    mail to: @user.email, subject: 'New FromThePage Note', reply_to: @note.collection.owner.email
  end

  def collection_reviewer(user, obj)
    @user = user
    @collection = obj
    mail to: @user.email, subject: "You've been added as a reviewer on #{@collection.title}", reply_to: @collection.owner.email
  end

  def collection_collaborator(user, obj)
    @user = user
    if obj.is_a?(Collection)
      @collection = obj
    else
      @collection = obj
    end
    mail to: @user.email, subject: "You've been added to #{@collection.title}", reply_to: @collection.owner.email
  end

  def work_collaborator(user, work)
    @user = user
    @work = work
    mail to: @user.email, subject: "You've been added to #{@work.title}", reply_to: @work.collection.owner.email
  end

  def nightly_user_activity(user_activity)
    @user_activity = user_activity
    mail to: @user_activity.user.email, subject: 'New FromThePage Activity'
  end

  def new_mobile_user(user, obj)
    @user = user
    @collection = obj
    mail to: @user.email, subject: "#{@collection.owner.display_name}'s #{@collection.title} Collection"
  end

  def metadata_csv_import_finished(user, result)
    @user = user
    @result = result

    if @result.rowset_errors.any?
      csv_data = CSV.generate(headers: true) do |csv|
        csv << [:error, :work_id, :title]

        @result.rowset_errors.each do |error|
          csv << [error[:error], error[:work_id], error[:title]]
        end
      end

      attachments['errors.csv'] = { mime_type: 'text/csv', content: csv_data }
    end

    mail to: @user.email, subject: I18n.t('user_mailer.metadata_csv_import_finished.subject')
  end

  def metadata_refresh_finished(user, result, id, type, logs)
    @user = user
    @result = result

    attachments['refresh_logs.txt'] = {
      mime_type: 'text/plain',
      content: logs.join("\n")
    }

    mail to: @user.email, subject: I18n.t('user_mailer.metadata_refresh_finished.subject', id: id, type: type)
  end

  private

  def add_inline_attachments!
    attachments.inline['logo.png'] = File.read("#{Rails.root}/app/assets/images/logo.png")
  end

  class Activity
    attr_accessor :user, :added_works, :active_note_pages

    def initialize(user:, added_works:, active_note_pages:)
      @user = user
      @added_works = added_works
      @active_note_pages = active_note_pages
    end

    class << self
      def build(user)
        # Find which pages the user has worked on
        user_page_ids ||= user.deeds.pluck(:page_id).uniq.compact

        Activity.new(
          user: user,
          added_works: works_added_to_users_collection_in_past_day(user),
          active_note_pages: user_pages_with_notes_added_in_past_day(user, user_page_ids)
        )
      end

      private

      def user_pages_with_notes_added_in_past_day(user, user_page_ids)
        pages_with_recent_notes = Page.joins(:deeds)
                                      .where(deeds: { deed_type: DeedType::NOTE_ADDED })
                                      .merge(Deed.past_day).distinct
                                      .where.not(deeds: { user_id: user.id })

        pages_with_recent_notes.where(id: user_page_ids).select do |page|
          last_note = page.deeds.where(deed_type: DeedType::NOTE_ADDED).last
          last_note.present? && last_note.user_id != user.id &&
            page.work.access_object(user) && page.work.user_can_transcribe?(user)
        end
      end

      def works_added_to_users_collection_in_past_day(user)
        # collections the user has worked in
        user_collection_ids = user.deeds.pluck(:collection_id).uniq
        # works that have been added to those collections by someone other than the user in the past day
        works = Work.where(collection_id: user_collection_ids).joins(:deeds)
                    .where(deeds: { deed_type: DeedType::WORK_ADDED })
                    .merge(Deed.past_day)
                    .where.not(deeds: { user_id: user.id })
                    .distinct

        works.select { |work| work.access_object(user) && work.user_can_transcribe?(user) }
      end
    end # end class << self

    def has_contributions?
      (
        @added_works +
        @active_note_pages
      ).any?
    end
  end # end Activity
end
