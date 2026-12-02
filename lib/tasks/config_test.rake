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
  # which leaves out AI, Elasticsearch and tracking. Optional features are
  # therefore checked by what is actually installed or enabled, never by which
  # release this is, so `main` needs no copy of its own.
  desc 'Check installation configuration and report every problem found'
  task check_installation_config: :environment do
    findings = []
    error = ->(message) { findings << [:error, message] }
    warning = ->(message) { findings << [:warning, message] }
    notice = ->(message) { findings << [:notice, message] }
    run = ->(command) { Kernel.system("#{command} > /dev/null 2>&1") }
    blank_vars = ->(names) { names.select { |name| ENV[name].blank? } }
    environment_file = "config/environments/#{Rails.env}.rb"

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

    # Storage
    if Rails.application.config.active_storage.service.to_s == 'linode'
      missing = blank_vars.call(['LINODE_ENDPOINT', 'LINODE_BUCKET', 'LINODE_ACCESS_KEY_ID', 'LINODE_SECRET_ACCESS_KEY'])
      unless missing.empty?
        error.call("ACTIVE_STORAGE_SERVICE is linode but #{missing.join(', ')} #{missing.one? ? 'is' : 'are'} blank; " \
                   'set them in .env or use ACTIVE_STORAGE_SERVICE=local')
      end
    end

    # Search
    if Object.const_defined?(:ELASTIC_ENABLED) && ELASTIC_ENABLED
      settings = Settings.elasticsearch
      if settings&.cloud_id.present?
        if settings.api_key.blank?
          error.call('ELASTIC_CLOUD_ID is set but ELASTIC_API_KEY is blank; set it in .env or turn off ELASTIC_ENABLED')
        end
      elsif settings&.host.blank?
        error.call('Elasticsearch is enabled but no server is configured; set ELASTIC_CLOUD_ID and ELASTIC_API_KEY ' \
                   '(or ELASTIC_HOST_URL in development) in .env, or turn off ELASTIC_ENABLED')
      end
    else
      notice.call('Elasticsearch is not enabled; the database will be used for searches')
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
    abort 'Configuration check found errors.' if findings.any? { |level, _| level == :error }

    puts 'Configuration check completed. Consider running rake fromthepage:check_email_config next.'
  end
end
