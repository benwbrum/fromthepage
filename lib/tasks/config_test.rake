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

  desc 'Check installation configuration and report every problem found'
  task check_installation_config: :environment do
    require 'installation_check'

    puts "Testing configuration for #{Rails.env} environment"
    if Rails.env.development?
      puts "WARNING:\tYou are testing the configuration of a development environment.\n\t\tIf you are trying to check a production server configuration, \n\t\trun this command with 'RAILS_ENV=production' added."
    end

    check = InstallationCheck.new.call
    puts check.report
    abort 'Configuration check found errors.' if check.errors?

    puts 'Configuration check completed. Consider running rake fromthepage:check_email_config next.'
  end
end
