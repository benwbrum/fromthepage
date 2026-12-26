# Waits for the page to settle before clicking, for JS feature specs (#6155).
module PageWaitHelpers
  # filter_table_controller.js re-renders part of the page in the background (e.g. a category's panel
  # after a click in the subjects tree) and marks <html> page-busy until it's done. Clicking before
  # then can hit an element that's about to be replaced, and the click is lost.
  def wait_for_page_idle
    expect(page).to have_no_css('html.page-busy')
  end

  # Opens a dl.dropdown menu (dropdown_controller.js) and waits for it to finish its 0.2s opening
  # animation. A link clicked while the menu is still scaling up can move out from under the click.
  def open_dropdown_menu(dropdown)
    dropdown.find('dt', match: :first).click
    expect(dropdown).to match_css('.open')
    menu = dropdown.find('dd', visible: :all)
    page.document.synchronize do
      opened = page.evaluate_script(<<~JS.squish, menu)
        getComputedStyle(arguments[0]).opacity === '1' &&
          ['none', 'matrix(1, 0, 0, 1, 0, 0)'].includes(getComputedStyle(arguments[0]).transform)
      JS
      raise Capybara::ExpectationNotMet, 'dropdown menu is still opening' unless opened
    end
    dropdown
  end
end

RSpec.configure do |config|
  config.include PageWaitHelpers, type: :feature
end
