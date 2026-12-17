# Simple Role Syntax
# ==================
# Supports bulk-adding hosts to roles, the primary server in each group
# is considered to be the first unless any hosts have the primary
# property set.  Don't declare `role :all`, it's a meta role.

role :app, %w[fromthepage@45.79.222.38]
role :db, %w[fromthepage@45.79.222.38]
# role :web, %w{deploy@example.com}


# Extended Server Syntax
# ======================
# This can be used to drop a more detailed server definition into the
# server list. The second argument is a, or duck-types, Hash and is
# used to set extended properties on the server.

# server 'example.com', user: 'deploy', roles: %w{web app}, my_property: :my_value
server '45.79.222.38', user: 'fromthepage', roles: %(app)


# Custom SSH Options
# ==================
# You may pass any option but keep in mind that net/ssh understands a
# limited set of options, consult[net/ssh documentation](http://net-ssh.github.io/net-ssh/classes/Net/SSH.html#method-c-start).
#
# Global options
# --------------
#  set :ssh_options, {
#    keys: %w(/home/rlisowski/.ssh/id_rsa),
#    forward_agent: false,
#    auth_methods: %w(password)
#  }
#
# And/or per server (overrides global)
# ------------------------------------
# server 'example.com',
#   user: 'user_name',
#   roles: %w{web app},
#   ssh_options: {
#     user: 'user_name', # overrides user setting above
#     keys: %w(/home/user_name/.ssh/id_rsa),
#     forward_agent: false,
#     auth_methods: %w(publickey password)
#     # password: 'please use keys'
#   }


set :branch, 'fromthepage.com'

# Production's rvm-auto.sh fails on the nested "rvm env --path" lookup.
# Run the selected Ruby directly and keep capistrano-bundler's bundle exec prefix.
set :rvm1_map_bins, []
ruby_version = File.read(File.expand_path('../../.ruby-version', __dir__)).strip

%i[ruby gem bundle rake rails].each do |command|
  SSHKit.config.command_map.prefix[command].unshift("/usr/share/rvm/bin/rvm #{ruby_version} do")
end
