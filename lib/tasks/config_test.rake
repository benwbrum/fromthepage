namespace :fromthepage do
  desc "Check email configuration and sendability.\n\nUsage: rake fromthepage:check_email_config[target@address.com]"
  task :check_email_config, [:target] => :environment  do  |t, args|
    raise "No email address specified to rake task!\n\n" unless args.target

    unless Rails.application.config.action_mailer.default_url_options
      raise "No hostname set for this site: update config/environments/#{Rails.env}.rb and set \n\tconfig.action_mailer.default_url_options =  { host: 'fromthepagehostname.domainname.org' }\n\n"
    end

    print "Testing configuration for #{Rails.env} environment\n"
    if Rails.env == 'development'
      print "WARNING:\tYou are testing the configuration of a development environment.\n\t\tIf you are trying to check a production server configuration, \n\t\trun this command with 'RAILS_ENV=production' added.\n"
    end
    unless Rails.application.config.action_mailer.default_options
      print "WARNING:\tNo default mailer options set.\n\t\tEdit config/environments/#{Rails.env}.rb and add:\n\t\tconfig.action_mailer.default_options\n"
    end

    target = args.target
    SystemMailer.config_test(target).deliver!
  end

  # Looks over a FromThePage install for missing or half-finished configuration
  # and reports every problem it finds, each with how to fix it.
  #
  # The same task ships on the hosted site and on the F/OSS release (`main`),
  # so it checks only what a self-hosted install needs. Hosted-only services
  # (Elasticsearch, Linode storage) are watched on fromthepage.com by
  # Workers::EnvCheck instead. Optional features are checked by what is
  # actually installed, never by which release this is, so `main` needs no
  # copy of its own.
  desc 'Check installation configuration and report every problem found'
  task check_installation_config: :environment do
    findings = []
    error = ->(message) { findings << [:error, message] }
    warning = ->(message) { findings << [:warning, message] }
    notice = ->(message) { findings << [:notice, message] }
    run = ->(command) { Kernel.system("#{command} > /dev/null 2>&1") }
    blank_vars = ->(names) { names.select { |name| ENV[name].blank? } }
    environment_file = "config/environments/#{Rails.env}.rb"
    solid_queue = ActiveJob::Base.queue_adapter_name == 'solid_queue'

    puts "Testing configuration for #{Rails.env} environment"
    if Rails.env.development?
      puts "WARNING:\tYou are testing the configuration of a development environment.\n\t\tIf you are trying to check a production server configuration, \n\t\trun this command with 'RAILS_ENV=production' added."
    end

    # Commands
    if !Object.const_defined?(:RAKE)
      error.call('RAKE is not set; background tasks like upload processing will not run. ' \
                 "Set it in #{environment_file}, e.g. RAKE = '/usr/bin/env rake'")
    elsif !run.call("#{RAKE} -T")
      error.call("#{RAKE} -T failed; check that the RAKE command in #{environment_file} works from the command line")
    end

    if !Object.const_defined?(:NEATO)
      error.call('NEATO is not set; the subject graph will not work. ' \
                 "Set it in #{environment_file}, e.g. NEATO = '/usr/bin/neato'")
    elsif !run.call("#{NEATO} -V")
      error.call("#{NEATO} -V failed; install the graphviz package or fix NEATO in #{environment_file}")
    end

    unless Object.const_defined?(:TEX_PATH)
      warning.call('TEX_PATH is not set; LaTeX mark-up will not render. ' \
                   "Set it in #{environment_file} to the directory that `which xelatex` prints")
    end
    { 'xelatex' => 'texlive-xetex', 'pdfcrop' => 'texlive-extra-utils', 'pdf2svg' => 'pdf2svg' }.each do |command, package|
      next if run.call("command -v #{command}")

      warning.call("#{command} is not installed; LaTeX mark-up will not render. " \
                   "On Debian and Ubuntu: sudo apt-get install #{package}")
    end

    # Accessible PDF export. The grover gem loads without Node.js, Puppeteer or
    # Chrome and only fails when it makes a PDF, so make a small one.
    begin
      Grover.new('<p>Test</p>').to_pdf
    rescue SystemCallError, Grover::Error => e
      fix =
        case e
        when Errno::ENOENT
          "Install Node.js, then run `npm ci --omit=dev` in #{Rails.root}"
        when Grover::DependencyError
          "Run `npm ci --omit=dev` in #{Rails.root}"
        else
          "As the user that runs the app, run `npx puppeteer browsers install chrome` in #{Rails.root}; " \
          'if Chrome is installed but does not start, see https://pptr.dev/troubleshooting'
        end
      warning.call("Grover could not make a PDF, so accessible PDF export will not work. #{fix}. " \
                   "The error was: #{e.message.squish.truncate(300)}")
    end

    # Image processing
    working_directory = File.join('public', 'images', 'working')
    unless File.writable?(Rails.root.join(working_directory))
      error.call("#{working_directory} is not writable; image uploads and processing will fail")
    end

    # Email
    if ActionMailer::Base.default_url_options[:host].blank?
      error.call("No hostname is set, so links in email will be broken. In #{environment_file} set " \
                 "config.action_mailer.default_url_options = { host: 'your.hostname.org' }")
    end

    if Object.const_defined?(:SMTP_ENABLED) && SMTP_ENABLED
      problem =
        case ActionMailer::Base.delivery_method
        when :postmark
          'no Postmark API token is set' if ActionMailer::Base.postmark_settings[:api_token].blank?
        when :smtp
          'no SMTP server address is set' if ActionMailer::Base.smtp_settings[:address].blank?
        when :test, :file
          "the mail delivery method is :#{ActionMailer::Base.delivery_method}, so mail never leaves this server"
        end
      if problem
        error.call("SMTP_ENABLED is true but #{problem}; either set SMTP_ENABLED = false in " \
                   "config/initializers/01fromthepage.rb or configure config.action_mailer in #{environment_file}")
      end
    else
      notice.call('SMTP_ENABLED is false; notification email will not be sent. ' \
                  'To send it, set SMTP_ENABLED = true in config/initializers/01fromthepage.rb and configure a mail server')
    end

    # Transkribus
    missing = blank_vars.call(['TRANSKRIBUS_USERNAME', 'TRANSKRIBUS_PASSWORD'])
    unless missing.empty?
      notice.call("#{missing.join(' and ')} #{missing.one? ? 'is' : 'are'} blank; " \
                  'Transkribus text recognition will not be available')
    end

    # AI providers, only where their gem is installed: gem name => [ENV var, feature name]
    {
      'gemini-ai' => ['GEMINI_API_KEY', 'Gemini'],
      'anthropic' => ['ANTHROPIC_API_KEY', 'Claude'],
      'ruby-openai' => ['OPENAI_ACCESS_TOKEN', 'OpenAI']
    }.each do |gem_name, (var, feature)|
      next unless Gem.loaded_specs.key?(gem_name)
      next if ENV[var].present?

      notice.call("#{var} is blank; #{feature} support will not be available")
    end

    # Project owners are made by an admin, so an install needs one before
    # anyone can start a project.
    begin
      unless User.where(admin: true).exists?
        warning.call('There is no admin account, so nobody can make project owners. ' \
                     'Sign up, then run in the Rails console: User.find_by(login: "your_login").update!(admin: true)')
      end

      # Solid Queue only runs jobs while its own process is up; without one they
      # queue forever. Other adapters, like Rails' default :async, need no worker.
      if solid_queue && !SolidQueue::Process.table_exists?
        error.call('The Solid Queue tables are missing, so background jobs cannot be queued. ' \
                   "Run RAILS_ENV=#{Rails.env} bundle exec rake db:migrate")
      elsif solid_queue &&
            !SolidQueue::Process.where(kind: 'Worker', last_heartbeat_at: SolidQueue.process_alive_threshold.ago..).exists?
        warning.call('No Solid Queue worker is running, so background jobs will be queued but never run. ' \
                     "Either keep `RAILS_ENV=#{Rails.env} bin/jobs` running alongside the web server, or set " \
                     "config.active_job.queue_adapter = :async in #{environment_file}. Async needs no extra process, but " \
                     'unfinished jobs are lost when the web server restarts or the rake task that queued them exits, ' \
                     'and config/recurring.yml is not run')
      end
    rescue ActiveRecord::ActiveRecordError => e
      error.call("Could not query the database (#{e.class}); check config/database.yml")
    end

    levels = [:error, :warning, :notice]
    if findings.empty?
      puts 'No problems found.'
    else
      # Errors first, then warnings, then notices; each group keeps the order found.
      findings.each_with_index.sort_by { |(level, _), index| [levels.index(level), index] }.each do |(level, message), _|
        puts "#{level.to_s.upcase.ljust(8)} #{message}"
      end
    end

    # A reminder only: crontabs aren't read and this never affects the result.
    # Lists just the tasks for features that are on: rake task => [schedule, purpose]
    unless Rails.env.development?
      scheduled = {
        'fromthepage:summarize_ahoy_activity_for_date' => ['0 1 * * *', 'Add up time spent transcribing, for reports'],
        'fromthepage:clean_bulk_exports[7]' => ['0 2 * * *', 'Delete bulk exports more than 7 days old']
      }
      # Solid Queue runs this one itself, from config/recurring.yml
      unless solid_queue
        scheduled['fromthepage:clean_printable'] = ['30 2 * * *', 'Delete printable exports more than a week old']
      end
      if Object.const_defined?(:SMTP_ENABLED) && SMTP_ENABLED
        scheduled['fromthepage:nightly_user_activity'] = ['0 3 * * *', 'Email transcribers about new activity']
        scheduled['fromthepage:collection_stats_by_owner'] = ['30 3 * * *', 'Email project owners about new activity']
      end
      if Object.const_defined?(:GUEST_TRANSCRIPTION_ENABLED) && GUEST_TRANSCRIPTION_ENABLED
        scheduled['fromthepage:guest_cleanup[1]'] = ['0 4 * * *', 'Remove guest accounts more than a day old']
      end
      if blank_vars.call(['TRANSKRIBUS_USERNAME', 'TRANSKRIBUS_PASSWORD']).empty?
        scheduled['fromthepage:transkribus:check_outstanding_requests'] = ['*/10 * * * *', 'Fetch finished Transkribus results']
      end

      # Capistrano deletes old releases, so cron has to go through its `current` link
      app_directory = Rails.root.to_s.sub(%r{/releases/\d+\z}, '/current')
      puts "\nREMINDER: these rake tasks are meant to run on a schedule. This check does not look at cron;\n" \
           "if you have not set them up, here are suggested crontab lines for the ones you want:\n\n"
      scheduled.each do |name, (schedule, purpose)|
        puts "# #{purpose}",
             "#{schedule} /bin/bash -l -c 'cd #{app_directory} && RAILS_ENV=#{Rails.env} bundle exec rake #{name}'"
      end
      puts
    end

    abort 'Configuration check found errors.' if findings.any? { |level, _| level == :error }

    puts 'Configuration check completed. Consider running rake fromthepage:check_email_config next.'
  end
end
