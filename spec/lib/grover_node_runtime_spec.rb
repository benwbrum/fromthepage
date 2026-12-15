require 'spec_helper'

describe GroverNodeRuntime do
  let(:root) { Pathname.new(Dir.mktmpdir) }

  after { FileUtils.rm_rf(root) }

  def install_node(package, script)
    path = root.join('node_modules', package, 'bin', 'node')
    FileUtils.mkdir_p(path.dirname)
    File.write(path, "#!/bin/sh\n#{script}\n")
    File.chmod(0o755, path)
    path.to_s
  end

  it 'returns the platform package binary when it reports a supported version' do
    node = install_node('node-linux-x64', 'echo v24.24.0')

    expect(described_class.bin(root)).to eq(node)
  end

  it 'finds the macOS arm64 package, which npm publishes as node-bin-darwin-arm64' do
    node = install_node('node-bin-darwin-arm64', 'echo v24.24.0')

    expect(described_class.bin(root)).to eq(node)
  end

  it 'returns nil when no platform package is installed, so Grover uses node on PATH' do
    expect(described_class.bin(root)).to be_nil
  end

  it 'skips a binary older than Puppeteer supports' do
    install_node('node-linux-x64', 'echo v22.0.0')

    expect(described_class.bin(root)).to be_nil
  end

  it 'skips a binary that fails to run' do
    install_node('node-linux-x64', 'exit 1')

    expect(described_class.bin(root)).to be_nil
  end

  it 'skips a binary whose version output is not a version' do
    install_node('node-linux-x64', 'echo "This file intentionally left blank"')

    expect(described_class.bin(root)).to be_nil
  end

  it 'skips a file that is not executable' do
    node = install_node('node-linux-x64', 'echo v24.24.0')
    File.chmod(0o644, node)

    expect(described_class.bin(root)).to be_nil
  end

  it 'skips a binary the OS cannot exec' do
    node = root.join('node_modules', 'node-linux-x64', 'bin', 'node')
    FileUtils.mkdir_p(node.dirname)
    File.binwrite(node, "\x7FELF garbage")
    File.chmod(0o755, node)

    expect(described_class.bin(root)).to be_nil
  end

  it 'is the runtime Grover is configured with in this checkout' do
    expect(Grover.configuration.js_runtime_bin).to eq(described_class.bin ? [described_class.bin] : ['node'])
  end
end
