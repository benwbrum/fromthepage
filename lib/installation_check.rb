# Looks over a FromThePage install for missing or half-finished configuration
# and reports every problem it finds, each with how to fix it.
#
# The same file ships on the hosted site and on the F/OSS release (`main`),
# which leaves out AI, Elasticsearch and tracking. Optional features are
# therefore checked by what is actually installed or enabled, never by which
# release this is, so `main` needs no copy of its own.
class InstallationCheck
  Finding = Struct.new(:level, :message)

  LEVELS = [:error, :warning, :notice].freeze
  WORKING_DIRECTORY = File.join('public', 'images', 'working')
  LINODE_VARS = ['LINODE_ENDPOINT', 'LINODE_BUCKET', 'LINODE_ACCESS_KEY_ID', 'LINODE_SECRET_ACCESS_KEY'].freeze
  TRANSKRIBUS_VARS = ['TRANSKRIBUS_USERNAME', 'TRANSKRIBUS_PASSWORD'].freeze
  # gem name => [ENV var, feature name]
  AI_PROVIDERS = {
    'gemini-ai' => ['GEMINI_API_KEY', 'Gemini'],
    'anthropic' => ['ANTHROPIC_API_KEY', 'Claude'],
    'ruby-openai' => ['OPENAI_ACCESS_TOKEN', 'OpenAI']
  }.freeze

  attr_reader :findings

  def initialize(env: ENV)
    @env = env
    @findings = []
  end

  def call
    @findings = []
    check_rake
    check_neato
    check_latex
    check_working_directory
    check_mailer
    check_storage
    check_search
    check_transkribus
    check_ai_providers
    check_admin_account
    self
  end

  def errors?
    findings.any? { |finding| finding.level == :error }
  end

  def report
    return 'No problems found.' if findings.empty?

    findings.sort_by { |finding| LEVELS.index(finding.level) }
            .map { |finding| "#{finding.level.to_s.upcase.ljust(8)} #{finding.message}" }
            .join("\n")
  end

  private

  def check_rake
    unless constant?(:RAKE)
      return error('RAKE is not set; background tasks like upload processing will not run. ' \
                   "Set it in #{environment_file}, e.g. RAKE = '/usr/bin/env rake'")
    end
    return if run("#{RAKE} -T")

    error("#{RAKE} -T failed; check that the RAKE command in #{environment_file} works from the command line")
  end

  def check_neato
    unless constant?(:NEATO)
      return error('NEATO is not set; the subject graph will not work. ' \
                   "Set it in #{environment_file}, e.g. NEATO = '/usr/bin/neato'")
    end
    return if run("#{NEATO} -V")

    error("#{NEATO} -V failed; install the graphviz package or fix NEATO in #{environment_file}")
  end

  def check_latex
    unless constant?(:TEX_PATH)
      warning('TEX_PATH is not set; LaTeX mark-up will not render. ' \
              "Set it in #{environment_file} to the directory that `which xelatex` prints")
    end

    {
      'xelatex' => 'texlive-xetex',
      'pdfcrop' => 'texlive-extra-utils',
      'pdf2svg' => 'pdf2svg'
    }.each do |command, package|
      next if command_available?(command)

      warning("#{command} is not installed; LaTeX mark-up will not render. " \
              "On Debian and Ubuntu: sudo apt-get install #{package}")
    end
  end

  def check_working_directory
    path = Rails.root.join(WORKING_DIRECTORY)
    return if File.writable?(path)

    error("#{WORKING_DIRECTORY} is not writable; image uploads and processing will fail")
  end

  def check_mailer
    if ActionMailer::Base.default_url_options[:host].blank?
      error("No hostname is set, so links in email will be broken. In #{environment_file} set " \
            "config.action_mailer.default_url_options = { host: 'your.hostname.org' }")
    end

    unless constant?(:SMTP_ENABLED) && SMTP_ENABLED
      return notice('SMTP_ENABLED is false; notification email will not be sent. ' \
                    'To send it, set SMTP_ENABLED = true in config/initializers/01fromthepage.rb and configure a mail server')
    end

    problem = mail_delivery_problem
    return unless problem

    error("SMTP_ENABLED is true but #{problem}; either set SMTP_ENABLED = false in " \
          "config/initializers/01fromthepage.rb or configure config.action_mailer in #{environment_file}")
  end

  def mail_delivery_problem
    case ActionMailer::Base.delivery_method
    when :postmark
      'no Postmark API token is set' if ActionMailer::Base.postmark_settings[:api_token].blank?
    when :smtp
      'no SMTP server address is set' if ActionMailer::Base.smtp_settings[:address].blank?
    when :test, :file
      "the mail delivery method is :#{ActionMailer::Base.delivery_method}, so mail never leaves this server"
    end
  end

  def check_storage
    return unless Rails.application.config.active_storage.service.to_s == 'linode'

    missing = blank_vars(LINODE_VARS)
    return if missing.empty?

    error("ACTIVE_STORAGE_SERVICE is linode but #{missing.join(', ')} #{missing.one? ? 'is' : 'are'} blank; " \
          'set them in .env or use ACTIVE_STORAGE_SERVICE=local')
  end

  def check_search
    unless constant?(:ELASTIC_ENABLED) && ELASTIC_ENABLED
      return notice('Elasticsearch is not enabled; the database will be used for searches')
    end

    settings = Settings.elasticsearch
    if settings&.cloud_id.present?
      return if settings.api_key.present?

      error('ELASTIC_CLOUD_ID is set but ELASTIC_API_KEY is blank; set it in .env or turn off ELASTIC_ENABLED')
    elsif settings&.host.blank?
      error('Elasticsearch is enabled but no server is configured; set ELASTIC_CLOUD_ID and ELASTIC_API_KEY ' \
            '(or ELASTIC_HOST_URL in development) in .env, or turn off ELASTIC_ENABLED')
    end
  end

  def check_transkribus
    missing = blank_vars(TRANSKRIBUS_VARS)
    return if missing.empty?

    notice("#{missing.join(' and ')} #{missing.one? ? 'is' : 'are'} blank; Transkribus text recognition will not be available")
  end

  def check_ai_providers
    AI_PROVIDERS.each do |gem_name, (var, feature)|
      next unless gem_installed?(gem_name)
      next if @env[var].present?

      notice("#{var} is blank; #{feature} support will not be available")
    end
  end

  # Project owners are made by an admin, so an install needs one before
  # anyone can start a project.
  def check_admin_account
    return if User.where(admin: true).exists?

    warning('There is no admin account, so nobody can make project owners. ' \
            'Sign up, then run in the Rails console: User.find_by(login: "your_login").update!(admin: true)')
  rescue ActiveRecord::ActiveRecordError => e
    error("Could not query the database (#{e.class}); check config/database.yml")
  end

  def environment_file
    "config/environments/#{Rails.env}.rb"
  end

  def constant?(name)
    Object.const_defined?(name)
  end

  def blank_vars(names)
    names.select { |name| @env[name].blank? }
  end

  def gem_installed?(name)
    Gem.loaded_specs.key?(name)
  end

  def command_available?(command)
    run("command -v #{command}")
  end

  def run(command)
    system("#{command} > /dev/null 2>&1")
  end

  def error(message)
    @findings << Finding.new(:error, message)
  end

  def warning(message)
    @findings << Finding.new(:warning, message)
  end

  def notice(message)
    @findings << Finding.new(:notice, message)
  end
end
