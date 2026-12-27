# Can run for hours, so it needs a persistent queue (Solid Queue). With the in-process :async
# adapter, the F/OSS release's default, it runs inside the web server and stops on a restart.
class SubjectHeadings::ValidateJob < ApplicationJob
  queue_as :subject_headings

  DATABASE_CONNECTION_ERRORS = [ActiveRecord::ConnectionFailed, ActiveRecord::ConnectionNotEstablished].freeze
  RECONNECT_DELAYS = [1, 2, 4].freeze
  CHECKPOINT_INTERVAL = 100
  CHECKPOINT_MAX_AGE = 1.minute

  class LeaseLost < StandardError; end

  retry_on(*DATABASE_CONNECTION_ERRORS, wait: 30.seconds, attempts: 5) do |job, _error|
    job.send(:mark_database_failure)
  end

  def perform(user_id:, validation_id:, token:)
    path = SubjectHeadings::ValidationLog.path
    Rails.logger.info("LC_AUTHORITY job_log #{ { validation_id: validation_id, job_id: job_id, path: path.to_s }.to_json}")
    SubjectHeadings::ValidationLog.open(validation_id: validation_id, job_id: job_id, token: token) do |logger|
      @validation_logger = logger
      log_event('execution_started', user_id: user_id)
      begin
        validate(user_id: user_id, validation_id: validation_id, token: token)
      rescue StandardError => e
        log_exception('execution_failed', e)
        raise
      ensure
        log_event('execution_ended')
      end
    end
  ensure
    @validation_logger = nil
  end

  # Solid Queue can lose its database connection at the same time as the validation.
  def retry_job(options = {})
    return super unless database_connection_error?(options[:error])

    retries = 0
    begin
      super
    rescue SolidQueue::Job::EnqueueError => e
      raise unless database_connection_error?(e.cause) && retries < 3

      retries += 1
      sleep(5 * retries)
      retry
    end
  end

  private

  def database_connection_error?(error)
    DATABASE_CONNECTION_ERRORS.any? { |type| error.is_a?(type) }
  end

  def mark_database_failure
    args = arguments.first
    validation = SubjectHeadingValidation.find_by(id: args[:validation_id], token: args[:token])
    return unless validation && (validation.status == 'queued' || same_worker?(validation))

    updated = current_state(validation).update_all(status: 'failed', completed_at: Time.current,
      error_message: 'The database connection was interrupted. Try again to resume validation.')
    return unless updated == 1
    requester = User.find_by(id: args[:user_id])
    notify(validation, validation.token, requester) if authorized_requester?(requester, validation)
  end

  def validate(user_id:, validation_id:, token:)
    validation = SubjectHeadingValidation.find_by(id: validation_id, token: token)
    unless validation
      log_event('obsolete_validation_or_token')
      return
    end
    requester = User.find_by(id: user_id)
    authorized = authorized_requester?(requester, validation)
    if validation.finished?
      log_event('already_finalized', status: validation.status)
      notify(validation, token, requester) if authorized
      return
    end
    # Redelivery of this job can resume immediately. Another job must wait for the lease to expire.
    return unless validation.status == 'queued' || validation.stalled? || earlier_execution?(validation)

    unless authorized
      log_event('requester_no_longer_authorized', user_id: user_id)
      current_state(validation).update_all(status: 'failed', completed_at: Time.current,
        error_message: 'The requester no longer has project access. Please validate the file again.')
      return
    end

    claim_stamp = Time.current
    worker_attempt = "#{job_id}:#{executions}"
    claimed = current_state(validation).update_all(status: 'running', updated_at: claim_stamp, worker_attempt: worker_attempt)
    log_event('claim_result', claimed: claimed, previous_status: validation.status)
    return unless claimed == 1

    worker = SubjectHeadingValidation.where(id: validation_id, token: token, worker_attempt: worker_attempt)
    attempts = worker.where(status: 'running')
    renew_lease = lambda do |**attributes|
      next_stamp = Time.current
      owned = write_validation_state(attempts.where(updated_at: claim_stamp),
        attributes.merge(updated_at: next_stamp),
        committed: attempts.where(updated_at: next_stamp), operation: 'renew_lease')
      raise LeaseLost unless owned == 1
      claim_stamp = next_stamp
    end

    begin
      attributes = process_rows(validation, renew_lease)
    rescue LeaseLost
      log_event('ownership_lost', row: @row_index)
      return
    rescue *DATABASE_CONNECTION_ERRORS
      raise
    rescue StandardError => e
      log_exception('processing_failed', e)
      attributes = { status: 'failed', completed_at: Time.current,
        error_message: 'Validation failed and no report could be produced. Please try again.' }
    end
    # Never attach old results to a replacement validation or a newer attempt.
    scope = attempts.where(updated_at: claim_stamp)
    begin
      updated = write_validation_state(scope, attributes,
        committed: worker.where(status: attributes[:status], completed_at: attributes[:completed_at]),
        operation: 'finalize')
      log_event('final_state_write', updated: updated, status: attributes[:status])
    rescue *DATABASE_CONNECTION_ERRORS
      raise
    rescue ActiveRecord::StatementInvalid => e
      log_exception('report_storage_failed', e)
      # A report-storage failure must not strand the validation in running.
      failure = { status: 'failed', completed_at: Time.current,
        error_message: 'The validation report could not be saved. Please try again.' }
      updated = write_validation_state(scope, failure,
        committed: worker.where(status: failure[:status], completed_at: failure[:completed_at]),
        operation: 'record_storage_failure')
      log_event('failure_state_write', updated: updated)
    end
    notify(validation, token, requester) if updated == 1
  end

  # These writes are fenced by the validation token, worker attempt and lease timestamp.
  # MySQL can commit an update before its connection drops. Check for that outcome
  # after reconnecting so a committed heartbeat does not look like a lost lease.
  def write_validation_state(scope, attributes, committed:, operation:)
    attempt = 0
    begin
      SubjectHeadingValidation.connection_pool.with_connection do |connection|
        if attempt.positive?
          connection.reconnect!
          log_event('database_reconnected', operation: operation, attempt: attempt, row: @row_index)
          return 1 if committed.exists?
        end
        scope.update_all(attributes)
      end
    rescue *DATABASE_CONNECTION_ERRORS => e
      delay = RECONNECT_DELAYS[attempt]
      raise unless delay

      attempt += 1
      log_event('database_reconnecting', operation: operation, attempt: attempt, row: @row_index,
        error_class: e.class.name, delay_seconds: delay)
      sleep(delay)
      retry
    end
  end

  def authorized_requester?(requester, validation)
    requester && (requester.admin? || requester.like_owner?(validation.transcription_field.collection))
  end

  def current_state(validation)
    SubjectHeadingValidation.where(id: validation.id, token: validation.token, status: validation.status,
      updated_at: validation.updated_at, worker_attempt: validation.worker_attempt)
  end

  def earlier_execution?(validation)
    worker_job_id, execution = validation.worker_attempt.to_s.split(':', 2)
    worker_job_id == job_id && execution.to_i < executions
  end

  def same_worker?(validation)
    validation.status == 'running' &&
      (validation.worker_attempt == "#{job_id}:#{executions}" || earlier_execution?(validation))
  end

  def process_rows(validation, renew_lease)
    heartbeat = lambda do
      renew_lease.call
      log_event('lease_renewed', row: @row_index)
    end
    lookup = SubjectHeadings::AuthorityLookup.new(heartbeat: heartbeat, logger: @validation_logger)
    checkpoint = validation.checkpoint || {}
    results = checkpoint.fetch('results', [])
    processed = checkpoint.fetch('processed_count', 0)
    consecutive_failures = checkpoint.fetch('consecutive_failures', 0)
    retrying = validation.report_csv.present?
    rows = retrying ? validation.report_rows : validation.source_rows
    start_index = results.size
    renew_lease.call(processed_count: processed)
    log_event('processing_started', total_rows: rows.size, retrying: retrying, resumed_at: start_index)

    memo = {}
    last_checkpoint = Time.current
    rows.drop(start_index).each_with_index do |row, index|
      @row_index = start_index + index + 1
      if !retrying || SubjectHeadingValidation::ERROR_RESULTS.include?(row['result'])
        row = row.slice('heading', 'uri')
        log_event('row_started', row: @row_index, total_rows: rows.size, heading: row['heading'], uri: row['uri'])
        # Check ownership before doing work, including when the authority response is cached.
        renew_lease.call(processed_count: processed)
        row, consecutive_failures = check_heading(row, lookup, consecutive_failures, memo)
        processed += 1
      end
      results << row
      if (@row_index % CHECKPOINT_INTERVAL).zero? || last_checkpoint <= CHECKPOINT_MAX_AGE.ago
        renew_lease.call(processed_count: processed,
          checkpoint: { 'results' => results, 'processed_count' => processed, 'consecutive_failures' => consecutive_failures })
        last_checkpoint = Time.current
      end
    end

    log_event('report_generation_started', rows: results.size)
    report = SubjectHeadings::Report.generate(results)
    log_event('report_generated', bytes: report.bytesize)
    raise ArgumentError, 'Validation report exceeds storage limit' if report.bytesize > SubjectHeadings::Import::MAX_REPORT_BYTES
    issues = results.any? { |row| SubjectHeadingValidation::ERROR_RESULTS.include?(row['result']) }
    { report_csv: report, checkpoint: nil, completed_at: Time.current, processed_count: processed,
      status: issues ? 'completed_with_issues' : 'completed', error_message: nil }
  end

  def check_heading(row, lookup, consecutive_failures, memo)
    key = [row['heading'], row['uri']]
    if consecutive_failures >= 3 && !memo.key?(key)
      log_event('row_not_checked', row: @row_index)
      return [row.merge('result' => 'not_checked', 'rationale' => 'No request made: further lookups stopped after three consecutive failed heading lookups. Please retry lookup errors later.'), consecutive_failures]
    end

    log_event('row_memo_hit', row: @row_index) if memo.key?(key)
    hits = memo[key] ||= row['uri'].present? ? lookup.call(row['heading'], identifier: row['uri']) : lookup.call(row['heading'])
    result = SubjectHeadings::Report.result(row, hits)
    log_event('row_finished', row: @row_index, result: result['result'])
    [result, 0]
  rescue SubjectHeadings::AuthorityLookup::LookupError => e
    log_event('row_lookup_error', row: @row_index, error: e.message, consecutive_failures: consecutive_failures + 1)
    [row.merge('result' => 'lookup_error', 'rationale' => e.message), consecutive_failures + 1]
  end

  def notify(validation, token, requester)
    validation.reload.with_lock do
      unless validation.token == token && validation.notified_at.nil?
        log_event('notification_skipped', already_notified: validation.notified_at.present?)
        return
      end
      log_event('notification_started')
      UserMailer.subject_heading_validation_finished(validation, recipient: requester).deliver_now
      validation.update!(notified_at: Time.current)
      log_event('notification_finished')
    end
  rescue ActiveRecord::RecordNotFound
    log_event('notification_validation_replaced')
  end

  def log_event(event, **data)
    (@validation_logger || Rails.logger).info("LC_AUTHORITY #{event} #{data.to_json}")
  end

  def log_exception(event, error)
    @validation_logger.error("LC_AUTHORITY #{event} #{ { error_class: error.class.name, error: error.message, backtrace: error.backtrace }.to_json}")
  end
end
