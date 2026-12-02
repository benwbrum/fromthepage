require 'spec_helper'
require 'rake'

describe 'fromthepage:check_installation_config' do
  before(:all) do
    Rake.application = Rake::Application.new
    Rails.application.load_tasks
  end

  let(:task) { Rake::Task['fromthepage:check_installation_config'] }
  let(:working_directory) { Rails.root.join('public', 'images', 'working') }
  let(:linode_vars) { ['LINODE_ENDPOINT', 'LINODE_BUCKET', 'LINODE_ACCESS_KEY_ID', 'LINODE_SECRET_ACCESS_KEY'] }
  # Every variable the task reads; the real ENV's values are hidden so each example controls them.
  let(:checked_vars) do
    linode_vars + [
      'TRANSKRIBUS_USERNAME', 'TRANSKRIBUS_PASSWORD', 'GEMINI_API_KEY', 'ANTHROPIC_API_KEY', 'OPENAI_ACCESS_TOKEN'
    ]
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
    stub_const('ELASTIC_ENABLED', false)
    allow(Kernel).to receive(:system).and_return(true)
    allow(File).to receive(:writable?).and_call_original
    allow(File).to receive(:writable?).with(working_directory).and_return(true)
    allow(ActionMailer::Base).to receive(:default_url_options).and_return(host: 'transcribe.example.org')
    allow(ActionMailer::Base).to receive(:delivery_method).and_return(:smtp)
    allow(ActionMailer::Base).to receive(:smtp_settings).and_return(address: 'mail.example.org')
    allow(User).to receive(:where).and_call_original
    allow(User).to receive(:where).with(admin: true).and_return(double(exists?: true))
  end

  it 'reports only the search notice for a fully configured install' do
    result = run_task

    expect(messages).to eq(['Elasticsearch is not enabled; the database will be used for searches'])
    expect(result[:status]).to eq(0)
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

  describe 'storage' do
    before { allow(Rails.application.config.active_storage).to receive(:service).and_return(:linode) }

    it 'errors when Linode storage is selected but its settings are blank' do
      env['LINODE_ENDPOINT'] = 'https://linode.example.org'
      env['LINODE_BUCKET'] = 'bucket'

      expect(findings_at(:error)).to include(
        'ACTIVE_STORAGE_SERVICE is linode but LINODE_ACCESS_KEY_ID, LINODE_SECRET_ACCESS_KEY are blank; ' \
        'set them in .env or use ACTIVE_STORAGE_SERVICE=local'
      )
    end

    it 'accepts Linode storage with every setting present' do
      linode_vars.each { |name| env[name] = 'value' }

      expect(findings_at(:error)).to be_empty
    end
  end

  describe 'search' do
    before { stub_const('ELASTIC_ENABLED', true) }

    it 'accepts Elastic Cloud with an API key' do
      allow(Settings).to receive(:elasticsearch).and_return(Config::Options.new(cloud_id: 'cloud', api_key: 'key'))

      expect(messages).to be_empty
    end

    it 'errors when Elastic Cloud has no API key' do
      allow(Settings).to receive(:elasticsearch).and_return(Config::Options.new(cloud_id: 'cloud', api_key: ''))

      expect(findings_at(:error)).to include(a_string_starting_with('ELASTIC_CLOUD_ID is set but ELASTIC_API_KEY is blank'))
    end

    it 'accepts a self-hosted Elasticsearch server' do
      allow(Settings).to receive(:elasticsearch).and_return(Config::Options.new(host: 'http://localhost:9200'))

      expect(messages).to be_empty
    end

    it 'errors when Elasticsearch is enabled with no server configured' do
      allow(Settings).to receive(:elasticsearch).and_return(nil)

      expect(findings_at(:error)).to include(a_string_starting_with('Elasticsearch is enabled but no server is configured'))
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

  describe 'report' do
    it 'lists errors first, then warnings, then notices' do
      hide_const('TEX_PATH')
      hide_const('NEATO')

      expect(finding_lines.map { |line| line.split.first }).to eq(['ERROR', 'WARNING', 'NOTICE'])
    end

    it 'says so when nothing was found' do
      stub_const('ELASTIC_ENABLED', true)
      allow(Settings).to receive(:elasticsearch).and_return(Config::Options.new(host: 'http://localhost:9200'))

      expect(run_task[:stdout]).to include('No problems found.')
    end
  end
end
