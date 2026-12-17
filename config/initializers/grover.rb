require Rails.root.join('lib', 'grover_node_runtime').to_s

Grover.configure do |config|
  # Grover uses require() to load Puppeteer's ES module. The worker's system
  # Node may be too old, so prefer the runtime installed alongside Puppeteer.
  node = GroverNodeRuntime.bin
  config.js_runtime_bin = [node] if node

  options = {
    # Grover intercepts the first navigation to serve our HTML. A real host
    # such as example.com can be loaded instead, so use a reserved .invalid one.
    # Keep it http: an https page makes Chrome upgrade http <img> requests
    # (IIIF, Internet Archive, hosts with a port) with no fallback, and the
    # images drop out of the PDF.
    display_url: 'http://export.invalid/',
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
