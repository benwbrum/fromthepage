require 'spec_helper'
require 'open3'

# SEC-06: bcrypt isn't in the Gemfile; Devise requires it lazily. By the time this spec runs, other examples have
# loaded it, so check the concern in a separate process with nothing else loaded.
describe LegacyPasswordHash do
  it 'loads bcrypt itself' do
    script = <<~RUBY
      require 'active_support'
      require 'active_support/concern'
      abort 'bcrypt already loaded' if defined?(BCrypt)
      load #{Rails.root.join('app/models/concerns/legacy_password_hash.rb').to_s.inspect}
      print BCrypt::Password.create('x', cost: 4).start_with?('$2')
    RUBY

    output, status = Open3.capture2e(RbConfig.ruby, '-e', script)

    expect(status).to be_success, output
    expect(output).to eq('true')
  end
end
