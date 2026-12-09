require 'spec_helper'
require 'rake'

describe 'fromthepage:check_installation_config' do
  before(:all) do
    Rake.application = Rake::Application.new
    Rails.application.load_tasks
  end

  let(:task) { Rake::Task['fromthepage:check_installation_config'] }
  let(:grover) { instance_double(Grover, to_pdf: '%PDF-') }
  let(:working_directory) { Rails.root.join('public', 'images', 'working') }
  # Every variable the task reads; the real ENV's values are hidden so each example controls them.
  let(:checked_vars) do
    ['TRANSKRIBUS_USERNAME', 'TRANSKRIBUS_PASSWORD', 'GEMINI_API_KEY', 'ANTHROPIC_API_KEY', 'OPENAI_ACCESS_TOKEN']
  end
  let(:env) do
    {
      'TRANSKRIBUS_USERNAME' => 'transkribus-user',
      'TRANSKRIBUS_PASSWORD' => 'transkribus-password',
      'GEMINI_API_KEY' => 'gemini-key',
      'ANTHROPIC_API_KEY' => 'anthropic-key',
      'OPENAI_ACCESS_TOKEN' => 'openai-token'
    }
  end

  let(:scheduled_tasks) do
    [
      'fromthepage:clean_bulk_exports[7]',
      'fromthepage:summarize_ahoy_activity_for_date',
      'fromthepage:clean_printable',
      'fromthepage:guest_cleanup[1]',
      'fromthepage:nightly_user_activity',
      'fromthepage:collection_stats_by_owner',
      'fromthepage:transkribus:check_outstanding_requests'
    ]
  end

  # Runs the task and returns what it printed and its exit status.
  def run_task
    stub_const('ENV', ENV.to_h.except(*checked_vars).merge(env))
    task.reenable

    stdout = StringIO.new
    stderr = StringIO.new
    original_stdout = $stdout
    original_stderr = $stderr
    $stdout = stdout
    $stderr = stderr
    status = 0
    begin
      task.invoke
    rescue SystemExit => e
      status = e.status
    ensure
      $stdout = original_stdout
      $stderr = original_stderr
    end

    { stdout: stdout.string, stderr: stderr.string, status: status }
  end

  def finding_lines
    run_task[:stdout].lines.map(&:chomp).grep(/\A(ERROR|WARNING|NOTICE) /)
  end

  def messages
    finding_lines.map { |line| line.split(/\s+/, 2).last }
  end

  def findings_at(level)
    finding_lines.select { |line| line.start_with?("#{level.to_s.upcase} ") }
                 .map { |line| line.split(/\s+/, 2).last }
  end

  def stub_command(command, succeeds:)
    allow(Kernel).to receive(:system).with("#{command} > /dev/null 2>&1").and_return(succeeds)
  end

  def stub_installed_gems(installed)
    specs = Gem.loaded_specs
    specs = installed ? specs.merge('gemini-ai' => double, 'anthropic' => double, 'ruby-openai' => double) : specs.except('gemini-ai', 'anthropic', 'ruby-openai')
    allow(Gem).to receive(:loaded_specs).and_return(specs)
  end

  # A fully configured install; each example breaks one thing.
  before do
    stub_const('RAKE', '/usr/bin/env rake')
    stub_const('NEATO', '/usr/bin/neato')
    stub_const('TEX_PATH', '/usr/bin/')
    stub_const('SMTP_ENABLED', true)
    stub_const('GUEST_TRANSCRIPTION_ENABLED', true)
    allow(Kernel).to receive(:system).and_return(true)
    allow(Grover).to receive(:new).and_return(grover)
    allow(File).to receive(:writable?).and_call_original
    allow(File).to receive(:writable?).with(working_directory).and_return(true)
    allow(ActionMailer::Base).to receive(:default_url_options).and_return(host: 'transcribe.example.org')
    allow(ActionMailer::Base).to receive(:delivery_method).and_return(:smtp)
    allow(ActionMailer::Base).to receive(:smtp_settings).and_return(address: 'mail.example.org')
    allow(User).to receive(:where).and_call_original
    allow(User).to receive(:where).with(admin: true).and_return(double(exists?: true))
  end

  it 'reports no problems for a fully configured install' do
    result = run_task

    expect(messages).to be_empty
    expect(result[:status]).to eq(0)
    expect(result[:stdout]).to include('No problems found.')
    expect(result[:stdout]).to include('Configuration check completed')
  end

  it 'reports every problem in one run instead of stopping at the first' do
    hide_const('RAKE')
    hide_const('NEATO')
    allow(ActionMailer::Base).to receive(:default_url_options).and_return({})

    expect(findings_at(:error).size).to eq(3)
  end

  it 'exits with a failure status when there are errors' do
    hide_const('RAKE')

    result = run_task

    expect(result[:status]).to eq(1)
    expect(result[:stdout]).to include('RAKE is not set')
    expect(result[:stderr]).to include('Configuration check found errors.')
    expect(result[:stdout]).not_to include('Configuration check completed')
  end

  describe 'commands' do
    it 'errors when RAKE is not set' do
      hide_const('RAKE')

      expect(findings_at(:error)).to include(a_string_starting_with('RAKE is not set'))
    end

    it 'errors when the RAKE command fails' do
      stub_command('/usr/bin/env rake -T', succeeds: false)

      expect(findings_at(:error)).to include(a_string_starting_with('/usr/bin/env rake -T failed'))
    end

    it 'errors when NEATO is not set' do
      hide_const('NEATO')

      expect(findings_at(:error)).to include(a_string_starting_with('NEATO is not set'))
    end

    it 'errors when the NEATO command fails' do
      stub_command('/usr/bin/neato -V', succeeds: false)

      expect(findings_at(:error)).to include(a_string_including('install the graphviz package'))
    end

    it 'warns when TEX_PATH is not set' do
      hide_const('TEX_PATH')

      expect(findings_at(:warning)).to include(a_string_starting_with('TEX_PATH is not set'))
    end

    it 'warns about each missing LaTeX tool with the package that provides it' do
      stub_command('command -v pdfcrop', succeeds: false)
      stub_command('command -v pdf2svg', succeeds: false)

      expect(findings_at(:warning)).to eq([
        'pdfcrop is not installed; LaTeX mark-up will not render. On Debian and Ubuntu: sudo apt-get install texlive-extra-utils',
        'pdf2svg is not installed; LaTeX mark-up will not render. On Debian and Ubuntu: sudo apt-get install pdf2svg'
      ])
    end

    it 'runs commands quietly through the shell' do
      run_task

      expect(Kernel).to have_received(:system).with('command -v xelatex > /dev/null 2>&1')
    end
  end

  describe 'accessible PDF export' do
    def pdf_warning_for(error)
      allow(grover).to receive(:to_pdf).and_raise(error)
      warnings = findings_at(:warning)

      expect(warnings).to contain_exactly(a_string_starting_with('Grover could not make a PDF'))
      warnings.first
    end

    it 'makes a PDF to check that Grover works' do
      run_task

      expect(grover).to have_received(:to_pdf)
    end

    it 'warns to install Node.js when it is missing' do
      expect(pdf_warning_for(Errno::ENOENT.new('node'))).to include('Install Node.js', 'npm ci --omit=dev')
    end

    it 'warns to install the npm packages when Puppeteer is missing' do
      warning = pdf_warning_for(Grover::DependencyError.new("Cannot find module 'puppeteer'."))

      expect(warning).to include('Run `npm ci --omit=dev`', "Cannot find module 'puppeteer'.")
      expect(warning).not_to include('Install Node.js')
    end

    it 'warns to install Chrome when it is missing or does not start, with the error on one line' do
      warning = pdf_warning_for(Grover::JavaScript::Error.new("Could not find Chrome (ver. 1).\n This can occur"))

      expect(warning).to include('npx puppeteer browsers install chrome', 'Could not find Chrome (ver. 1). This can occur')
    end

    it 'does not fail the check' do
      allow(grover).to receive(:to_pdf).and_raise(Grover::Error)

      expect(run_task[:status]).to eq(0)
    end
  end

  it 'errors when the image working directory is not writable' do
    allow(File).to receive(:writable?).with(working_directory).and_return(false)

    expect(findings_at(:error)).to include('public/images/working is not writable; image uploads and processing will fail')
  end

  describe 'email' do
    it 'errors when no mailer hostname is set' do
      allow(ActionMailer::Base).to receive(:default_url_options).and_return({})

      expect(findings_at(:error)).to include(a_string_starting_with('No hostname is set'))
    end

    it 'notes that email is off when SMTP_ENABLED is false' do
      stub_const('SMTP_ENABLED', false)

      expect(findings_at(:notice)).to include(a_string_starting_with('SMTP_ENABLED is false'))
    end

    it 'errors when SMTP is enabled without an SMTP server address' do
      allow(ActionMailer::Base).to receive(:smtp_settings).and_return({})

      expect(findings_at(:error)).to include(
        a_string_starting_with('SMTP_ENABLED is true but no SMTP server address is set; either set SMTP_ENABLED = false')
      )
    end

    it 'errors when SMTP is enabled with Postmark but no API token' do
      allow(ActionMailer::Base).to receive(:delivery_method).and_return(:postmark)
      allow(ActionMailer::Base).to receive(:postmark_settings).and_return(api_token: '')

      expect(findings_at(:error)).to include(a_string_starting_with('SMTP_ENABLED is true but no Postmark API token is set'))
    end

    it 'accepts Postmark with an API token' do
      allow(ActionMailer::Base).to receive(:delivery_method).and_return(:postmark)
      allow(ActionMailer::Base).to receive(:postmark_settings).and_return(api_token: 'token')

      expect(findings_at(:error)).to be_empty
    end

    it 'errors when SMTP is enabled but mail is only written locally' do
      allow(ActionMailer::Base).to receive(:delivery_method).and_return(:test)

      expect(findings_at(:error)).to include(a_string_including('the mail delivery method is :test'))
    end
  end

  describe 'Transkribus' do
    it 'notes when both credentials are blank' do
      env.delete('TRANSKRIBUS_USERNAME')
      env['TRANSKRIBUS_PASSWORD'] = ''

      expect(findings_at(:notice)).to include(
        'TRANSKRIBUS_USERNAME and TRANSKRIBUS_PASSWORD are blank; Transkribus text recognition will not be available'
      )
    end

    it 'notes when one credential is blank' do
      env.delete('TRANSKRIBUS_PASSWORD')

      expect(findings_at(:notice)).to include(
        'TRANSKRIBUS_PASSWORD is blank; Transkribus text recognition will not be available'
      )
    end
  end

  describe 'AI providers' do
    it 'notes a blank key for an installed provider' do
      env.delete('GEMINI_API_KEY')
      stub_installed_gems(true)

      expect(findings_at(:notice)).to include('GEMINI_API_KEY is blank; Gemini support will not be available')
    end

    it 'says nothing about a provider whose gem is not installed, as on the F/OSS release' do
      env.delete('GEMINI_API_KEY')
      env.delete('ANTHROPIC_API_KEY')
      env.delete('OPENAI_ACCESS_TOKEN')
      stub_installed_gems(false)

      expect(messages).not_to include(a_string_including('support will not be available'))
    end
  end

  describe 'admin account' do
    it 'warns when there is no admin to make project owners' do
      allow(User).to receive(:where).with(admin: true).and_return(double(exists?: false))

      expect(findings_at(:warning)).to include(a_string_starting_with('There is no admin account'))
    end

    it 'errors when the database cannot be queried' do
      allow(User).to receive(:where).with(admin: true).and_raise(ActiveRecord::ConnectionNotEstablished)

      expect(findings_at(:error)).to include(
        'Could not query the database (ActiveRecord::ConnectionNotEstablished); check config/database.yml'
      )
    end
  end

  describe 'background jobs' do
    def register_worker(kind: 'Worker', last_heartbeat_at: Time.current)
      SolidQueue::Process.create!(kind: kind, name: "#{kind}-spec", pid: 1, last_heartbeat_at: last_heartbeat_at)
    end

    let(:adapter_name) { 'solid_queue' }
    let(:no_worker) { a_string_starting_with('No Solid Queue worker is running') }

    before do
      SolidQueue::Process.delete_all
      allow(ActiveJob::Base).to receive(:queue_adapter_name).and_return(adapter_name)
    end

    after { SolidQueue::Process.delete_all }

    it 'warns with both fixes when no Solid Queue worker is running' do
      expect(findings_at(:warning)).to contain_exactly(
        no_worker.and(a_string_including('bin/jobs', 'config.active_job.queue_adapter = :async'))
      )
      expect(run_task[:status]).to eq(0)
    end

    it 'says nothing when a worker is running' do
      register_worker

      expect(messages).to be_empty
    end

    it 'warns when the only worker has stopped sending heartbeats' do
      register_worker(last_heartbeat_at: 10.minutes.ago)

      expect(findings_at(:warning)).to include(no_worker)
    end

    it 'does not count other Solid Queue processes as workers' do
      register_worker(kind: 'Dispatcher')

      expect(findings_at(:warning)).to include(no_worker)
    end

    it 'errors when the Solid Queue tables have not been migrated' do
      allow(SolidQueue::Process).to receive(:table_exists?).and_return(false)

      expect(findings_at(:error)).to contain_exactly(a_string_including('Solid Queue tables are missing', 'db:migrate'))
    end

    context 'with the async adapter, as on the F/OSS release' do
      let(:adapter_name) { 'async' }

      it 'says nothing' do
        expect(messages).to be_empty
      end
    end
  end

  describe 'cron reminder' do
    def suggested_tasks
      run_task[:stdout].scan(/bundle exec rake (\S+)'$/).flatten
    end

    it 'suggests the periodic tasks without reporting a problem' do
      result = run_task

      expect(suggested_tasks).to match_array(scheduled_tasks)
      expect(result[:stdout]).to include('No problems found.', 'REMINDER: these rake tasks are meant to run on a schedule')
      expect(result[:status]).to eq(0)
    end

    it 'gives crontab lines that survive Capistrano releases' do
      allow(Rails).to receive(:root).and_return(Pathname.new('/srv/fromthepage/releases/20261210000000'))
      allow(File).to receive(:writable?).and_return(true)

      expect(run_task[:stdout]).to include(
        "# Remove guest accounts more than a day old\n" \
        "0 4 * * * /bin/bash -l -c 'cd /srv/fromthepage/current && RAILS_ENV=test bundle exec rake fromthepage:guest_cleanup[1]'\n"
      )
    end

    it 'leaves out tasks for features that are off' do
      stub_const('GUEST_TRANSCRIPTION_ENABLED', false)
      stub_const('SMTP_ENABLED', false)
      env.delete('TRANSKRIBUS_PASSWORD')

      expect(suggested_tasks).to match_array(scheduled_tasks.first(3))
    end

    it 'leaves clean_printable to Solid Queue when that is the adapter' do
      allow(ActiveJob::Base).to receive(:queue_adapter_name).and_return('solid_queue')

      expect(suggested_tasks).to match_array(scheduled_tasks - ['fromthepage:clean_printable'])
    end

    it 'is not shown on a development machine' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('development'))

      expect(run_task[:stdout]).not_to include('REMINDER')
    end
  end

  describe 'report' do
    it 'lists errors first, then warnings, then notices' do
      hide_const('TEX_PATH')
      hide_const('NEATO')
      env.delete('TRANSKRIBUS_USERNAME')

      expect(finding_lines.map { |line| line.split.first }).to eq(['ERROR', 'WARNING', 'NOTICE'])
    end
  end
end
