Grover.configure do |config|
  # Grover uses require() to load Puppeteer's ES module. The worker's system
  # Node may be too old, so prefer the runtime installed alongside Puppeteer.
  node = Rails.root.join('node_modules', '.bin', 'node')
  config.js_runtime_bin = [node.to_s] if node.executable?

  options = {
    # Grover intercepts the first navigation to serve our HTML. An HTTP
    # upgrade can consume that interception and leave Chrome printing an error.
    display_url: 'https://export.invalid/',
    format: 'A4',
    prefer_css_page_size: true,

    margin: {
      top: '1in',
      bottom: '1in',
      left: '1in',
      right: '1in'
    },

    emulate_media: 'print',
    cache: false,
    bypass_csp: true,

    wait_until: 'networkidle0',

    launch_args: [
      '--font-render-hinting=medium',
      '--disable-font-subpixel-positioning'
    ],

    user_agent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120 Safari/537.36',

    scale: 0.75,
    viewport: {
      width: 1920,
      height: 1080
    },

    extra_http_headers: {
      'Accept-Language' => 'en-US'
    }
  }

  if ENV['CI'] == 'true'
    options[:launch_args] ||= []
    options[:launch_args] += [
      '--no-sandbox',
      '--disable-setuid-sandbox',
      '--disable-dev-shm-usage',
      '--disable-gpu'
    ]
  end

  config.options = options
end
