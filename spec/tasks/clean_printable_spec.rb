require 'spec_helper'
require 'rake'

describe 'fromthepage:clean_printable' do
  before(:all) do
    Rake.application = Rake::Application.new
    Rails.application.load_tasks
  end

  let(:task) { Rake::Task['fromthepage:clean_printable'] }
  let(:job) { instance_double(Export::CleanPrintableJob, perform: nil) }

  before do
    allow(Export::CleanPrintableJob).to receive(:new).and_return(job)
    task.reenable
  end

  it 'runs the cleanup in the rake process' do
    task.invoke

    expect(job).to have_received(:perform).with(no_args)
  end

  it 'lets failures reach cron' do
    allow(job).to receive(:perform).and_raise(Errno::EACCES)

    expect { task.invoke }.to raise_error(Errno::EACCES)
  end
end
