namespace :fromthepage do
  # For cron on installs that don't run Solid Queue, which otherwise runs the
  # same job from config/recurring.yml.
  desc 'Delete printable exports more than a week old'
  task clean_printable: :environment do
    # Not perform_now: its retries would be queued in this process and hide the error from cron.
    Export::CleanPrintableJob.new.perform
  end
end
