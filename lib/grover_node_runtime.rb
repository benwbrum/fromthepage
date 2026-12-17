require 'open3'

# Finds the Node runtime Grover should use for PDF export.
#
# Grover loads Puppeteer's ES module with require(), which needs a newer Node than some
# workers have on PATH. package.json locks a per-platform Node package
# (node-linux-x64, node-bin-darwin-arm64, ...) as an optional dependency, so npm installs
# only the one for this machine, with its integrity hash checked and no install script.
#
# A local binary is used only if it runs and is new enough. Otherwise this returns nil and
# Grover keeps its default: `node` on PATH.
module GroverNodeRuntime
  MINIMUM_VERSION = Gem::Version.new('22.12.0')
  PACKAGE_GLOB = 'node_modules/{node,node-bin}-*/bin/node'.freeze

  def self.bin(root = Rails.root)
    Dir.glob(PACKAGE_GLOB, base: root.to_s).sort.each do |relative|
      path = File.join(root.to_s, relative)
      return path if usable?(path)
    end

    nil
  end

  def self.usable?(path)
    return false unless File.file?(path) && File.executable?(path)

    output, status = Open3.capture2e(path, '--version')
    status.success? && Gem::Version.new(output.strip.delete_prefix('v')) >= MINIMUM_VERSION
  rescue SystemCallError, ArgumentError
    false
  end
end
